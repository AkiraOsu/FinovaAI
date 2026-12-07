import { betaZodTool } from "@anthropic-ai/sdk/helpers/beta/zod";
import { z } from "zod";
import type { ChargesService } from "../charges/charges.service.js";
import { PERIOD_LABELS, type PeriodKey, type StatsService, periodRange } from "../stats/stats.service.js";

export interface ChartSpec {
  type: "bar" | "line";
  title: string;
  /** Unidad de los valores: "cents" (dinero) o "count" (número de ventas). */
  unit: "cents" | "count";
  points: { label: string; value: number }[];
}

const PERIODS = Object.keys(PERIOD_LABELS) as [PeriodKey, ...PeriodKey[]];
const Period = z.enum(PERIODS).describe("Periodo en hora de la Ciudad de México");

const json = (v: unknown) => JSON.stringify(v);

/**
 * Herramientas del asistente. Todas consultan la base de datos con el `businessId` del usuario autenticado:
 * el modelo no puede pedir datos de otro negocio porque el id no es un parámetro.
 * Los montos se devuelven en centavos; el modelo los convierte a pesos al responder.
 */
export function buildAssistantTools(ctx: {
  businessId: string;
  stats: StatsService;
  charges: ChargesService;
  charts: ChartSpec[];
}) {
  const { businessId, stats, charges, charts } = ctx;

  return [
    betaZodTool({
      name: "get_sales_summary",
      description:
        "Total cobrado (centavos), número de ventas y ticket promedio de un periodo. Solo cuenta pagos confirmados.",
      inputSchema: z.object({ period: Period }),
      run: async ({ period }) => json(await stats.summary(businessId, period)),
    }),
    betaZodTool({
      name: "compare_periods",
      description: "Compara ventas de dos periodos, por ejemplo this_week contra last_week. Devuelve el cambio porcentual.",
      inputSchema: z.object({ current: Period, previous: Period }),
      run: async ({ current, previous }) => json(await stats.compare(businessId, current, previous)),
    }),
    betaZodTool({
      name: "get_daily_sales",
      description: "Ventas por día (centavos y número de ventas) de un periodo.",
      inputSchema: z.object({ period: Period }),
      run: async ({ period }) => json(await stats.daily(businessId, periodRange(period))),
    }),
    betaZodTool({
      name: "get_best_days",
      description: "Los días con más ingresos dentro de un periodo.",
      inputSchema: z.object({ period: Period, limit: z.number().int().min(1).max(10).default(3) }),
      run: async ({ period, limit }) => json(await stats.bestDays(businessId, period, limit)),
    }),
    betaZodTool({
      name: "get_sales_by_hour",
      description: "Ventas agrupadas por hora del día (0 a 23) en un periodo.",
      inputSchema: z.object({ period: Period }),
      run: async ({ period }) => json(await stats.byHour(businessId, period)),
    }),
    betaZodTool({
      name: "get_sales_by_weekday",
      description: "Ventas agrupadas por día de la semana en un periodo.",
      inputSchema: z.object({ period: Period }),
      run: async ({ period }) => json(await stats.byWeekday(businessId, period)),
    }),
    betaZodTool({
      name: "get_top_concepts",
      description:
        "Conceptos de cobro con más ingresos. FINOVA no tiene catálogo de productos: el concepto es el texto que el comerciante escribió al cobrar.",
      inputSchema: z.object({ period: Period, limit: z.number().int().min(1).max(10).default(5) }),
      run: async ({ period, limit }) => json(await stats.topConcepts(businessId, period, limit)),
    }),
    betaZodTool({
      name: "list_recent_charges",
      description: "Últimos cobros con su estado (PENDING, SUCCEEDED, FAILED, CANCELLED), monto y concepto.",
      inputSchema: z.object({
        status: z.enum(["PENDING", "SUCCEEDED", "FAILED", "CANCELLED"]).optional(),
        limit: z.number().int().min(1).max(20).default(10),
      }),
      run: async ({ status, limit }) => {
        const list = await charges.list(businessId, { status, limit });
        return json(
          list.map((c) => ({
            amountCents: c.amountCents,
            concept: c.concept,
            status: c.status,
            createdAt: c.createdAt,
            isSimulated: c.isSimulated,
          })),
        );
      },
    }),
    betaZodTool({
      name: "show_chart",
      description:
        "Muestra una gráfica en la app debajo de tu respuesta. El servidor calcula los valores desde la base de datos; tú solo eliges la métrica y el periodo.",
      inputSchema: z.object({
        metric: z.enum(["daily_sales", "sales_by_weekday", "sales_by_hour", "top_concepts"]),
        period: Period,
        title: z.string().max(60),
      }),
      run: async ({ metric, period, title }) => {
        if (charts.length >= 2) return "Ya se muestran 2 gráficas; no se agregó otra.";
        charts.push(await buildChart(stats, businessId, metric, period, title));
        return "Gráfica agregada.";
      },
    }),
  ];
}

export type ChartMetric = "daily_sales" | "sales_by_weekday" | "sales_by_hour" | "top_concepts";

/** Construye la gráfica con datos reales; el modelo nunca aporta los valores. */
export async function buildChart(
  stats: StatsService,
  businessId: string,
  metric: ChartMetric,
  period: PeriodKey,
  title: string,
): Promise<ChartSpec> {
  switch (metric) {
    case "daily_sales": {
      const days = await stats.daily(businessId, periodRange(period));
      return {
        type: days.length > 14 ? "line" : "bar",
        title,
        unit: "cents",
        points: days.map((d) => ({ label: d.date.slice(5), value: d.totalCents })),
      };
    }
    case "sales_by_weekday": {
      const days = await stats.byWeekday(businessId, period);
      // Lunes primero, como en el calendario mexicano.
      const ordered = [...days.slice(1), days[0]!];
      return {
        type: "bar",
        title,
        unit: "cents",
        points: ordered.map((d) => ({ label: d.name.slice(0, 3), value: d.totalCents })),
      };
    }
    case "sales_by_hour": {
      const hours = (await stats.byHour(businessId, period)).filter((h) => h.hour >= 6 && h.hour <= 23);
      return { type: "bar", title, unit: "count", points: hours.map((h) => ({ label: `${h.hour}h`, value: h.count })) };
    }
    case "top_concepts": {
      const top = await stats.topConcepts(businessId, period, 6);
      return {
        type: "bar",
        title,
        unit: "cents",
        points: top.map((t) => ({ label: t.concept.slice(0, 20), value: t.totalCents })),
      };
    }
  }
}
