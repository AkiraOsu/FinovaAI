import type { Db } from "../../db/db.js";

/**
 * Estadísticas calculadas SOLO con pagos registrados en la base de datos (dinero confirmado por el proveedor).
 * Las fechas se agrupan en la zona horaria de la Ciudad de México.
 */
export const TZ = "America/Mexico_City";

export type PeriodKey =
  | "today"
  | "yesterday"
  | "this_week"
  | "last_week"
  | "this_month"
  | "last_month"
  | "last_7_days"
  | "last_30_days"
  | "this_year";

export const PERIOD_LABELS: Record<PeriodKey, string> = {
  today: "hoy",
  yesterday: "ayer",
  this_week: "esta semana",
  last_week: "la semana pasada",
  this_month: "este mes",
  last_month: "el mes pasado",
  last_7_days: "los últimos 7 días",
  last_30_days: "los últimos 30 días",
  this_year: "este año",
};

export interface PaymentPoint {
  amount_cents: number;
  paid_at: Date;
  concept: string;
  is_simulated: boolean;
}

export interface Totals {
  totalCents: number;
  count: number;
  averageTicketCents: number;
  simulatedCount: number;
}

export interface DayPoint {
  date: string; // YYYY-MM-DD (CDMX)
  totalCents: number;
  count: number;
}

export const WEEKDAYS = ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"];

// ─── Utilidades de fechas en CDMX ───────────────────────────────────
const partsFmt = new Intl.DateTimeFormat("en-CA", {
  timeZone: TZ,
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  hourCycle: "h23",
  weekday: "short",
});

export function cdmxParts(d: Date) {
  const p = Object.fromEntries(partsFmt.formatToParts(d).map((x) => [x.type, x.value]));
  const weekday = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].indexOf(p.weekday!);
  return { date: `${p.year}-${p.month}-${p.day}`, hour: Number(p.hour), weekday };
}

/** Suma días a una fecha YYYY-MM-DD (aritmética de calendario, sin zona horaria). */
export function addDays(date: string, days: number): string {
  const d = new Date(`${date}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** Rango [from, to) en fechas de calendario CDMX. */
export function periodRange(key: PeriodKey, now = new Date()): { from: string; to: string } {
  const { date: today, weekday } = cdmxParts(now);
  const tomorrow = addDays(today, 1);
  const mondayOffset = (weekday + 6) % 7;
  const monday = addDays(today, -mondayOffset);
  const firstOfMonth = `${today.slice(0, 8)}01`;
  const prevMonthFirst = (() => {
    const [y, m] = today.split("-").map(Number) as [number, number];
    const pm = m === 1 ? 12 : m - 1;
    const py = m === 1 ? y - 1 : y;
    return `${py}-${String(pm).padStart(2, "0")}-01`;
  })();
  switch (key) {
    case "today":
      return { from: today, to: tomorrow };
    case "yesterday":
      return { from: addDays(today, -1), to: today };
    case "this_week":
      return { from: monday, to: tomorrow };
    case "last_week":
      return { from: addDays(monday, -7), to: monday };
    case "this_month":
      return { from: firstOfMonth, to: tomorrow };
    case "last_month":
      return { from: prevMonthFirst, to: firstOfMonth };
    case "last_7_days":
      return { from: addDays(today, -6), to: tomorrow };
    case "last_30_days":
      return { from: addDays(today, -29), to: tomorrow };
    case "this_year":
      return { from: `${today.slice(0, 4)}-01-01`, to: tomorrow };
  }
}

export class StatsService {
  constructor(
    private readonly db: Db,
    private readonly now: () => Date = () => new Date(),
  ) {}

  /** Pagos del negocio en los últimos ~13 meses (volumen de una PyME; se agrega en memoria). */
  async payments(businessId: string): Promise<PaymentPoint[]> {
    return this.db.query<PaymentPoint>(
      `SELECT p.amount_cents, p.paid_at, c.concept, p.is_simulated
       FROM payments p JOIN charges c ON c.id = p.charge_id
       WHERE p.business_id = $1 AND p.paid_at >= $2::timestamptz - interval '400 days'
       ORDER BY p.paid_at ASC`,
      [businessId, this.now()],
    );
  }

  inRange(points: PaymentPoint[], range: { from: string; to: string }) {
    return points.filter((p) => {
      const d = cdmxParts(new Date(p.paid_at)).date;
      return d >= range.from && d < range.to;
    });
  }

  totals(points: PaymentPoint[]): Totals {
    const totalCents = points.reduce((s, p) => s + p.amount_cents, 0);
    return {
      totalCents,
      count: points.length,
      averageTicketCents: points.length ? Math.round(totalCents / points.length) : 0,
      simulatedCount: points.filter((p) => p.is_simulated).length,
    };
  }

  /** Hora actual del servicio (inyectable en pruebas). */
  clock(): Date {
    return this.now();
  }

  async hasAnyPayment(businessId: string): Promise<boolean> {
    const r = await this.db.query("SELECT 1 FROM payments WHERE business_id = $1 LIMIT 1", [businessId]);
    return r.length > 0;
  }

  async summary(businessId: string, period: PeriodKey) {
    const range = periodRange(period, this.now());
    const pts = this.inRange(await this.payments(businessId), range);
    return { period, label: PERIOD_LABELS[period], ...range, ...this.totals(pts) };
  }

  async compare(businessId: string, current: PeriodKey, previous: PeriodKey) {
    const all = await this.payments(businessId);
    const a = this.totals(this.inRange(all, periodRange(current, this.now())));
    const b = this.totals(this.inRange(all, periodRange(previous, this.now())));
    const changePct = b.totalCents > 0 ? Math.round(((a.totalCents - b.totalCents) / b.totalCents) * 1000) / 10 : null;
    return {
      current: { period: current, label: PERIOD_LABELS[current], ...a },
      previous: { period: previous, label: PERIOD_LABELS[previous], ...b },
      changePct,
    };
  }

  async daily(businessId: string, range: { from: string; to: string }): Promise<DayPoint[]> {
    const pts = this.inRange(await this.payments(businessId), range);
    const map = new Map<string, DayPoint>();
    for (let d = range.from; d < range.to; d = addDays(d, 1)) map.set(d, { date: d, totalCents: 0, count: 0 });
    for (const p of pts) {
      const k = cdmxParts(new Date(p.paid_at)).date;
      const e = map.get(k);
      if (e) {
        e.totalCents += p.amount_cents;
        e.count += 1;
      }
    }
    return [...map.values()];
  }

  async bestDays(businessId: string, period: PeriodKey, limit = 3) {
    const days = await this.daily(businessId, periodRange(period, this.now()));
    return days
      .filter((d) => d.count > 0)
      .sort((a, b) => b.totalCents - a.totalCents)
      .slice(0, limit)
      .map((d) => ({ ...d, weekday: WEEKDAYS[new Date(`${d.date}T12:00:00Z`).getUTCDay()] }));
  }

  async byHour(businessId: string, period: PeriodKey) {
    const pts = this.inRange(await this.payments(businessId), periodRange(period, this.now()));
    const hours = Array.from({ length: 24 }, (_, h) => ({ hour: h, totalCents: 0, count: 0 }));
    for (const p of pts) {
      const h = hours[cdmxParts(new Date(p.paid_at)).hour]!;
      h.totalCents += p.amount_cents;
      h.count += 1;
    }
    return hours;
  }

  async byWeekday(businessId: string, period: PeriodKey) {
    const pts = this.inRange(await this.payments(businessId), periodRange(period, this.now()));
    const days = WEEKDAYS.map((name, i) => ({ weekday: i, name, totalCents: 0, count: 0 }));
    for (const p of pts) {
      const d = days[cdmxParts(new Date(p.paid_at)).weekday]!;
      d.totalCents += p.amount_cents;
      d.count += 1;
    }
    return days;
  }

  /** Ingresos por concepto del cobro (FINOVA aún no tiene catálogo de productos). */
  async topConcepts(businessId: string, period: PeriodKey, limit = 5) {
    const pts = this.inRange(await this.payments(businessId), periodRange(period, this.now()));
    const map = new Map<string, { concept: string; totalCents: number; count: number }>();
    for (const p of pts) {
      const key = p.concept.trim().toLowerCase() || "(sin concepto)";
      const e = map.get(key) ?? { concept: p.concept.trim() || "(sin concepto)", totalCents: 0, count: 0 };
      e.totalCents += p.amount_cents;
      e.count += 1;
      map.set(key, e);
    }
    return [...map.values()].sort((a, b) => b.totalCents - a.totalCents).slice(0, limit);
  }

  /** Datos del dashboard en una sola llamada. */
  async overview(businessId: string) {
    const all = await this.payments(businessId);
    const now = this.now();
    const t = (k: PeriodKey) => this.totals(this.inRange(all, periodRange(k, now)));
    const last7 = periodRange("last_7_days", now);
    const daily = await this.daily(businessId, last7);
    const pendingRows = await this.db.query<{ n: number }>(
      "SELECT count(*)::int AS n FROM charges WHERE business_id = $1 AND status = 'PENDING'",
      [businessId],
    );
    return {
      today: t("today"),
      yesterday: t("yesterday"),
      week: t("this_week"),
      lastWeek: t("last_week"),
      month: t("this_month"),
      lastMonth: t("last_month"),
      last7Days: daily,
      pendingCharges: pendingRows[0]?.n ?? 0,
      hasData: all.length > 0,
    };
  }

  /** Reporte de estadísticas para un rango (7d, 30d o 12m). */
  async report(businessId: string, range: "7d" | "30d" | "12m") {
    const now = this.now();
    const all = await this.payments(businessId);
    const today = cdmxParts(now).date;
    const tomorrow = addDays(today, 1);
    if (range === "12m") {
      const months: { month: string; totalCents: number; count: number }[] = [];
      const [y, m] = today.split("-").map(Number) as [number, number];
      for (let i = 11; i >= 0; i--) {
        const d = new Date(Date.UTC(y, m - 1 - i, 1));
        months.push({ month: d.toISOString().slice(0, 7), totalCents: 0, count: 0 });
      }
      for (const p of all) {
        const k = cdmxParts(new Date(p.paid_at)).date.slice(0, 7);
        const e = months.find((x) => x.month === k);
        if (e) {
          e.totalCents += p.amount_cents;
          e.count += 1;
        }
      }
      const from = `${months[0]!.month}-01`;
      const current = this.totals(this.inRange(all, { from, to: tomorrow }));
      return { range, series: months.map((x) => ({ label: x.month, totalCents: x.totalCents, count: x.count })), totals: current, previousTotals: null, changePct: null, byWeekday: await this.byWeekday(businessId, "this_year"), byHour: await this.byHour(businessId, "this_year"), topConcepts: await this.topConcepts(businessId, "this_year") };
    }
    const days = range === "7d" ? 7 : 30;
    const cur = { from: addDays(today, -(days - 1)), to: tomorrow };
    const prev = { from: addDays(cur.from, -days), to: cur.from };
    const totals = this.totals(this.inRange(all, cur));
    const previousTotals = this.totals(this.inRange(all, prev));
    const changePct =
      previousTotals.totalCents > 0
        ? Math.round(((totals.totalCents - previousTotals.totalCents) / previousTotals.totalCents) * 1000) / 10
        : null;
    const series = (await this.daily(businessId, cur)).map((d) => ({ label: d.date, totalCents: d.totalCents, count: d.count }));
    const periodKey: PeriodKey = range === "7d" ? "last_7_days" : "last_30_days";
    return {
      range,
      series,
      totals,
      previousTotals,
      changePct,
      byWeekday: await this.byWeekday(businessId, periodKey),
      byHour: await this.byHour(businessId, periodKey),
      topConcepts: await this.topConcepts(businessId, periodKey),
    };
  }
}
