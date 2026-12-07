import Anthropic from "@anthropic-ai/sdk";
import type { FastifyBaseLogger } from "fastify";
import { formatMxn } from "../../lib/money.js";
import type { ChargesService } from "../charges/charges.service.js";
import { type PeriodKey, type StatsService, PERIOD_LABELS } from "../stats/stats.service.js";
import { type ChartSpec, buildAssistantTools, buildChart } from "./assistant.tools.js";

export interface ChatTurn {
  role: "user" | "assistant";
  content: string;
}

export interface AssistantReply {
  text: string;
  charts: ChartSpec[];
  /** "claude": respuesta del modelo. "rules": asistente básico sin IA (no hay credenciales de Claude). */
  source: "claude" | "rules";
  hasData: boolean;
}

const SYSTEM_PROMPT = `Eres el asistente financiero de FINOVA AI para un comercio en México.
Respondes en español de México, en 1 a 4 frases cortas, con montos en pesos (formato $1,234.50 MXN).

Reglas de datos:
- Usa SOLO cifras que te devuelvan las herramientas. Nunca estimes, redondees de más ni inventes números.
- Las herramientas devuelven dinero en centavos: divide entre 100 antes de mostrarlo.
- Si una herramienta no devuelve ventas para el periodo, dilo tal cual ("No tengo ventas registradas esta semana").
- Si la pregunta pide datos que FINOVA no guarda (inventario, gastos, costos, clientes, productos), explica que ese dato no está registrado.
- Si algún resultado trae simulatedCount mayor que 0, aclara que incluye cobros de SIMULACIÓN que no son dinero real.
- Cuando una comparación o tendencia se entienda mejor con una gráfica, llama a show_chart.
- No das asesoría de inversión, crédito ni impuestos; sugiere consultar a un profesional.
La fecha y hora se manejan en la zona horaria de la Ciudad de México.`;

export class AssistantService {
  private client: Anthropic | null = null;

  constructor(
    private readonly stats: StatsService,
    private readonly charges: ChargesService,
    private readonly opts: {
      model: string;
      effort: "low" | "medium" | "high" | "xhigh" | "max";
      apiKey?: string;
      /** false desactiva Claude (pruebas). */
      enabled?: boolean;
      log?: FastifyBaseLogger;
    },
  ) {}

  private getClient(): Anthropic {
    // Sin apiKey explícita, el SDK busca ANTHROPIC_API_KEY o el perfil de `ant auth login`.
    this.client ??= new Anthropic(this.opts.apiKey ? { apiKey: this.opts.apiKey } : {});
    return this.client;
  }

  async ask(businessId: string, history: ChatTurn[], question: string): Promise<AssistantReply> {
    const hasData = await this.stats.hasAnyPayment(businessId);
    if (this.opts.enabled === false) return this.rules(businessId, question, hasData);

    const charts: ChartSpec[] = [];
    try {
      const runner = this.getClient().beta.messages.toolRunner({
        model: this.opts.model,
        max_tokens: 4096,
        max_iterations: 8,
        thinking: { type: "adaptive" },
        output_config: { effort: this.opts.effort },
        // Si el modelo declina por política, la API reintenta con el modelo de respaldo predeterminado.
        betas: ["server-side-fallback-2026-07-01"],
        fallbacks: "default",
        system: SYSTEM_PROMPT,
        tools: buildAssistantTools({ businessId, stats: this.stats, charges: this.charges, charts }),
        messages: [...history.slice(-10), { role: "user", content: question }],
      });
      const final = await runner.runUntilDone();

      if (final.stop_reason === "refusal") {
        return { text: "No puedo ayudarte con esa pregunta. Pregúntame sobre las ventas de tu negocio.", charts: [], source: "claude", hasData };
      }
      const text = final.content
        .filter((b): b is Anthropic.Beta.BetaTextBlock => b.type === "text")
        .map((b) => b.text)
        .join("\n")
        .trim();
      if (final.stop_reason === "max_tokens" && !text) {
        return { text: "La respuesta quedó incompleta. Intenta con una pregunta más corta.", charts, source: "claude", hasData };
      }
      return { text: text || "No encontré una respuesta. Intenta preguntarlo de otra forma.", charts, source: "claude", hasData };
    } catch (err) {
      if (err instanceof Anthropic.CredentialsError || err instanceof Anthropic.AuthenticationError) {
        this.opts.log?.warn("Asistente: sin credenciales de Claude, se usa el asistente básico");
        return this.rules(businessId, question, hasData);
      }
      if (err instanceof Anthropic.RateLimitError || err instanceof Anthropic.InternalServerError || err instanceof Anthropic.APIConnectionError) {
        this.opts.log?.warn({ status: "status" in err ? err.status : undefined }, "Asistente: Claude no disponible, se usa el asistente básico");
        return this.rules(businessId, question, hasData);
      }
      throw err;
    }
  }

  /**
   * Asistente básico sin IA: reconoce preguntas frecuentes y responde con datos reales.
   * Se usa cuando el backend no tiene credenciales de Claude o la API no responde.
   */
  async rules(businessId: string, question: string, hasData: boolean): Promise<AssistantReply> {
    const base = { source: "rules" as const, hasData };
    if (!hasData) {
      return {
        ...base,
        charts: [],
        text: "Aún no tengo ventas registradas. Cuando cobres con FINOVA podré decirte cuánto vendes y cuándo.",
      };
    }
    const q = normalize(question);
    const period = detectPeriod(q);
    const label = PERIOD_LABELS[period];

    if (/(mejor|mas vend|mayor).*(dia)|dia.*(mejor|mas)/.test(q)) {
      const best = await this.stats.bestDays(businessId, period === "today" ? "this_month" : period, 3);
      if (!best.length) return { ...base, charts: [], text: `No tengo ventas registradas en ${label}.` };
      const b = best[0]!;
      return {
        ...base,
        text: `Tu mejor día en ${period === "today" ? "este mes" : label} fue el ${b.weekday} ${b.date.slice(8)}/${b.date.slice(5, 7)} con ${formatMxn(b.totalCents)} en ${b.count} ventas.`,
        charts: [await buildChart(this.stats, businessId, "daily_sales", period === "today" ? "this_month" : period, "Ventas por día")],
      };
    }
    if (/(hora|horario)/.test(q)) {
      const hours = await this.stats.byHour(businessId, period === "today" ? "last_30_days" : period);
      const top = [...hours].sort((a, b) => b.count - a.count)[0]!;
      if (!top.count) return { ...base, charts: [], text: `No tengo ventas registradas en ${label}.` };
      return {
        ...base,
        text: `Tu hora con más ventas es de ${top.hour}:00 a ${top.hour + 1}:00, con ${top.count} ventas.`,
        charts: [await buildChart(this.stats, businessId, "sales_by_hour", period === "today" ? "last_30_days" : period, "Ventas por hora")],
      };
    }
    if (/(concepto|producto|que vend)/.test(q)) {
      const top = await this.stats.topConcepts(businessId, period === "today" ? "this_month" : period, 3);
      if (!top.length) return { ...base, charts: [], text: `No tengo ventas registradas en ${label}.` };
      const list = top.map((t) => `${t.concept} (${formatMxn(t.totalCents)})`).join(", ");
      return { ...base, charts: [], text: `FINOVA no guarda productos, solo el concepto de cada cobro. Los conceptos con más ingresos: ${list}.` };
    }
    if (/(compar|vs|contra|mejor que|peor que|creci|baj)/.test(q)) {
      const [cur, prev] = comparePair(period);
      const c = await this.stats.compare(businessId, cur, prev);
      const change =
        c.changePct === null
          ? `No hubo ventas en ${PERIOD_LABELS[prev]} para comparar.`
          : `Eso es ${c.changePct >= 0 ? "+" : ""}${c.changePct}% contra ${PERIOD_LABELS[prev]} (${formatMxn(c.previous.totalCents)}).`;
      return { ...base, charts: [], text: `Vendiste ${formatMxn(c.current.totalCents)} ${PERIOD_LABELS[cur]}. ${change}` };
    }
    if (/(gasto|costo|inventario|cliente|utilidad|ganancia neta|impuesto)/.test(q)) {
      return {
        ...base,
        charts: [],
        text: "Ese dato no está registrado en FINOVA. Solo tengo los cobros y pagos confirmados de tu negocio.",
      };
    }
    const s = await this.stats.summary(businessId, period);
    const sim = s.simulatedCount ? ` Incluye ${s.simulatedCount} ${s.simulatedCount === 1 ? "cobro" : "cobros"} de SIMULACIÓN, no son dinero real.` : "";
    const text = s.count
      ? `Vendiste ${formatMxn(s.totalCents)} ${label} en ${s.count} ${s.count === 1 ? "venta" : "ventas"}. Ticket promedio: ${formatMxn(s.averageTicketCents)}.${sim}`
      : `No tengo ventas registradas ${label}.`;
    return { ...base, charts: [], text };
  }
}

const normalize = (s: string) =>
  s
    .toLowerCase()
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "");

function detectPeriod(q: string): PeriodKey {
  if (/semana pasada/.test(q)) return "last_week";
  if (/mes pasado/.test(q)) return "last_month";
  if (/ayer/.test(q)) return "yesterday";
  if (/30 dias|ultimo mes/.test(q)) return "last_30_days";
  if (/7 dias/.test(q)) return "last_7_days";
  if (/(este )?ano/.test(q) && /ano/.test(q)) return "this_year";
  if (/mes/.test(q)) return "this_month";
  if (/semana/.test(q)) return "this_week";
  return "today";
}

function comparePair(p: PeriodKey): [PeriodKey, PeriodKey] {
  switch (p) {
    case "this_month":
    case "last_month":
      return ["this_month", "last_month"];
    case "today":
    case "yesterday":
      return ["today", "yesterday"];
    default:
      return ["this_week", "last_week"];
  }
}
