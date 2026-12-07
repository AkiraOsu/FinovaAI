import { formatMxn } from "../../lib/money.js";
import type { GoalProgress, GoalsService } from "../goals/goals.service.js";
import {
  type PaymentPoint,
  type StatsService,
  type Totals,
  WEEKDAYS,
  addDays,
  cdmxParts,
  periodRange,
} from "../stats/stats.service.js";

/**
 * Business Pulse: resume la actividad real del negocio y genera recomendaciones con evidencia.
 * Cada insight trae los números que lo respaldan. Si faltan datos, se reporta en `needsMoreData`
 * en lugar de inventar una tendencia.
 */
export interface Insight {
  id: string;
  tone: "positive" | "neutral" | "warning";
  title: string;
  text: string;
  evidence: Record<string, number | string>;
}

export interface Pulse {
  generatedAt: Date;
  headline: string;
  today: Totals;
  /** Mismo día de la semana pasada, hasta la misma hora. */
  sameDayLastWeek: Totals;
  todayChangePct: number | null;
  week: Totals;
  lastWeekToDate: Totals;
  month: Totals;
  peakHour: { hour: number; count: number } | null;
  quietWindow: { fromHour: number; toHour: number; count: number } | null;
  bestWeekday: { weekday: string; averageCents: number } | null;
  goals: GoalProgress[];
  insights: Insight[];
  needsMoreData: string[];
  hasData: boolean;
}

const pct = (a: number, b: number) => (b > 0 ? Math.round(((a - b) / b) * 1000) / 10 : null);
const hourOf = (p: PaymentPoint) => cdmxParts(new Date(p.paid_at)).hour;
const dateOf = (p: PaymentPoint) => cdmxParts(new Date(p.paid_at)).date;
const plural = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

export class BusinessPulseService {
  constructor(
    private readonly stats: StatsService,
    private readonly goals: GoalsService,
  ) {}

  async pulse(businessId: string): Promise<Pulse> {
    const now = this.stats.clock();
    const { date: today, hour } = cdmxParts(now);
    const all = await this.stats.payments(businessId);
    const t = (pts: PaymentPoint[]) => this.stats.totals(pts);
    const range = (from: string, to: string) => this.stats.inRange(all, { from, to });

    const todayPts = range(today, addDays(today, 1));
    const lastWeekDay = addDays(today, -7);
    const sameDayPts = range(lastWeekDay, today).filter((p) => dateOf(p) === lastWeekDay && hourOf(p) <= hour);
    const todayT = t(todayPts);
    const sameDayT = t(sameDayPts);

    const week = periodRange("this_week", now);
    const daysIntoWeek = Math.round((new Date(`${today}T12:00:00Z`).getTime() - new Date(`${week.from}T12:00:00Z`).getTime()) / 86_400_000);
    const lastWeekFrom = addDays(week.from, -7);
    const lastWeekToDate = range(lastWeekFrom, addDays(lastWeekFrom, daysIntoWeek)).concat(
      range(addDays(lastWeekFrom, daysIntoWeek), addDays(lastWeekFrom, daysIntoWeek + 1)).filter((p) => hourOf(p) <= hour),
    );
    const weekT = t(range(week.from, week.to));
    const lastWeekToDateT = t(lastWeekToDate);
    const monthT = t(this.stats.inRange(all, periodRange("this_month", now)));

    const last30 = range(addDays(today, -29), addDays(today, 1));
    const last56 = range(addDays(today, -56), today);
    const goals = await this.goals.current(businessId);

    const insights: Insight[] = [];
    const needsMoreData: string[] = [];

    // Horas: pico y ventana de menor actividad dentro del horario en que sí hay ventas.
    let peakHour: Pulse["peakHour"] = null;
    let quietWindow: Pulse["quietWindow"] = null;
    if (last30.length >= 30) {
      const hours = Array.from({ length: 24 }, () => 0);
      for (const p of last30) hours[hourOf(p)]! += 1;
      const active = hours.map((n, h) => ({ h, n })).filter((x) => x.n > 0);
      const top = [...active].sort((a, b) => b.n - a.n)[0]!;
      peakHour = { hour: top.h, count: top.n };
      insights.push({
        id: "peak_hour",
        tone: "neutral",
        title: "Hora pico",
        text: `Tu hora con más ventas es de ${top.h}:00 a ${top.h + 1}:00 (${plural(top.n, "venta", "ventas")} en 30 días).`,
        evidence: { hour: top.h, sales: top.n, sample: last30.length },
      });
      const first = active[0]!.h;
      const last = active.at(-1)!.h;
      if (last - first >= 3) {
        let best: { from: number; n: number } | null = null;
        for (let h = first; h + 1 <= last; h++) {
          const n = hours[h]! + hours[h + 1]!;
          if (!best || n < best.n) best = { from: h, n };
        }
        if (best) {
          quietWindow = { fromHour: best.from, toHour: best.from + 2, count: best.n };
          insights.push({
            id: "quiet_window",
            tone: "neutral",
            title: "Horario tranquilo",
            text: `Tu horario con menos actividad es entre las ${best.from}:00 y las ${best.from + 2}:00 (${plural(best.n, "venta", "ventas")} en 30 días). Puede servir para una promoción.`,
            evidence: { fromHour: best.from, toHour: best.from + 2, sales: best.n, sample: last30.length },
          });
        }
      }
    } else {
      needsMoreData.push(`Para detectar tus horarios necesito 30 ventas en los últimos 30 días (llevas ${last30.length}).`);
    }

    // Día de la semana con más ventas en las últimas 8 semanas.
    let bestWeekday: Pulse["bestWeekday"] = null;
    const weeksWithSales = new Set(last56.map((p) => weekKey(dateOf(p)))).size;
    if (last56.length >= 20 && weeksWithSales >= 3) {
      const byWd = Array.from({ length: 7 }, () => 0);
      for (const p of last56) byWd[cdmxParts(new Date(p.paid_at)).weekday]! += p.amount_cents;
      const avgs = byWd.map((total) => total / 8);
      const overall = avgs.reduce((s, x) => s + x, 0) / 7;
      const top = avgs.map((avg, wd) => ({ wd, avg })).sort((a, b) => b.avg - a.avg)[0]!;
      bestWeekday = { weekday: WEEKDAYS[top.wd]!, averageCents: Math.round(top.avg) };
      if (overall > 0 && top.avg >= overall * 1.2) {
        insights.push({
          id: "best_weekday",
          tone: "positive",
          title: "Tu mejor día",
          text: `Tus ventas suelen aumentar los ${WEEKDAYS[top.wd]}: ${formatMxn(Math.round(top.avg))} en promedio, ${Math.round((top.avg / overall - 1) * 100)}% arriba de un día normal.`,
          evidence: { weekday: WEEKDAYS[top.wd]!, averageCents: Math.round(top.avg), overallAverageCents: Math.round(overall), weeks: 8 },
        });
      }
    } else {
      needsMoreData.push("Para saber qué día vendes más necesito 20 ventas repartidas en al menos 3 semanas.");
    }

    // Ticket promedio: esta semana contra la anterior completa.
    const lastWeekFull = t(range(lastWeekFrom, week.from));
    if (weekT.count >= 5 && lastWeekFull.count >= 5) {
      const change = pct(weekT.averageTicketCents, lastWeekFull.averageTicketCents)!;
      if (Math.abs(change) >= 10) {
        insights.push({
          id: "ticket_change",
          tone: change > 0 ? "positive" : "warning",
          title: "Ticket promedio",
          text: `Tu ticket promedio ${change > 0 ? "subió" : "bajó"} ${Math.abs(change)}% esta semana: ${formatMxn(weekT.averageTicketCents)} contra ${formatMxn(lastWeekFull.averageTicketCents)}.`,
          evidence: { thisWeekCents: weekT.averageTicketCents, lastWeekCents: lastWeekFull.averageTicketCents, changePct: change },
        });
      }
    } else if (weekT.count > 0) {
      needsMoreData.push("Para comparar tu ticket promedio necesito 5 ventas esta semana y 5 la semana pasada.");
    }

    // Semana a la fecha contra la semana pasada al mismo punto.
    const weekChange = pct(weekT.totalCents, lastWeekToDateT.totalCents);
    if (weekChange !== null && lastWeekToDateT.count >= 3 && weekT.count >= 1 && Math.abs(weekChange) >= 10) {
      insights.push({
        id: "week_to_date",
        tone: weekChange > 0 ? "positive" : "warning",
        title: "Semana",
        text: `Llevas ${formatMxn(weekT.totalCents)} esta semana, ${weekChange > 0 ? "+" : ""}${weekChange}% contra la semana pasada al mismo punto.`,
        evidence: { thisWeekCents: weekT.totalCents, lastWeekToDateCents: lastWeekToDateT.totalCents, changePct: weekChange },
      });
    }

    // Caída inusual: hoy contra la mediana del mismo día de las últimas 4 semanas, hasta esta hora.
    const baselines = [7, 14, 21, 28].map((d) => {
      const day = addDays(today, -d);
      return all.filter((p) => dateOf(p) === day && hourOf(p) <= hour).reduce((s, p) => s + p.amount_cents, 0);
    });
    const withSales = baselines.filter((x) => x > 0);
    if (withSales.length >= 3) {
      const median = [...baselines].sort((a, b) => a - b)[2]!; // mediana alta de 4 valores
      if (median > 0 && todayT.totalCents < median * 0.5) {
        insights.push({
          id: "unusual_drop",
          tone: "warning",
          title: "Actividad baja",
          text: `Hoy vas por debajo de lo normal: ${formatMxn(todayT.totalCents)} hasta las ${hour}:00, cuando un ${WEEKDAYS[cdmxParts(now).weekday]} típico llevas ${formatMxn(median)}.`,
          evidence: { todayCents: todayT.totalCents, typicalCents: median, hour, weeksCompared: 4 },
        });
      }
    }

    // Metas.
    for (const g of goals) {
      if (g.reached) {
        insights.push({
          id: `goal_${g.period}`,
          tone: "positive",
          title: "Meta cumplida",
          text: `Cumpliste tu meta de ${g.label}: ${formatMxn(g.collectedCents)} de ${formatMxn(g.targetCents)}.`,
          evidence: { targetCents: g.targetCents, collectedCents: g.collectedCents },
        });
      } else if (g.progressPct >= 80) {
        insights.push({
          id: `goal_${g.period}`,
          tone: "positive",
          title: "Cerca de tu meta",
          text: `Estás cerca de tu meta de ${g.label}: llevas ${g.progressPct}% y te faltan ${formatMxn(g.remainingCents)}.`,
          evidence: { targetCents: g.targetCents, collectedCents: g.collectedCents, progressPct: g.progressPct },
        });
      }
    }

    return {
      generatedAt: now,
      headline: headline(todayT, sameDayT),
      today: todayT,
      sameDayLastWeek: sameDayT,
      todayChangePct: pct(todayT.totalCents, sameDayT.totalCents),
      week: weekT,
      lastWeekToDate: lastWeekToDateT,
      month: monthT,
      peakHour,
      quietWindow,
      bestWeekday,
      goals,
      insights,
      needsMoreData,
      hasData: all.length > 0,
    };
  }
}

function headline(today: Totals, sameDay: Totals): string {
  if (today.count === 0) {
    return sameDay.count > 0
      ? `Hoy aún no registras ventas. El mismo día de la semana pasada llevabas ${formatMxn(sameDay.totalCents)} a esta hora.`
      : "Hoy aún no registras ventas.";
  }
  let s = `Hoy realizaste ${plural(today.count, "transacción", "transacciones")}. Tu importe promedio por operación fue de ${formatMxn(today.averageTicketCents)}.`;
  const change = pct(today.totalCents, sameDay.totalCents);
  if (change !== null) {
    s += ` Tus ventas ${change >= 0 ? "aumentaron" : "bajaron"} ${Math.abs(change)}% respecto al mismo día de la semana pasada a esta hora.`;
  } else {
    s += " El mismo día de la semana pasada no tenías ventas a esta hora.";
  }
  if (today.simulatedCount > 0) s += ` Incluye ${plural(today.simulatedCount, "cobro", "cobros")} de SIMULACIÓN.`;
  return s;
}

/** Lunes de la semana de una fecha YYYY-MM-DD. */
function weekKey(date: string): string {
  const wd = new Date(`${date}T12:00:00Z`).getUTCDay();
  return addDays(date, -((wd + 6) % 7));
}
