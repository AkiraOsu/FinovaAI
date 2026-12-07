import type { Db } from "../../db/db.js";
import { Errors } from "../../lib/errors.js";
import { formatMxn } from "../../lib/money.js";
import type { AuditService } from "../audit/audit.service.js";
import { TZ, WEEKDAYS, addDays, cdmxParts, type StatsService } from "../stats/stats.service.js";

export type GoalPeriod = "day" | "week" | "month";

export const GOAL_LABELS: Record<GoalPeriod, string> = { day: "hoy", week: "esta semana", month: "este mes" };

export interface GoalProgress {
  id: string;
  period: GoalPeriod;
  label: string;
  startsOn: string;
  /** Último día incluido en la meta. */
  endsOn: string;
  targetCents: number;
  /** Solo pagos confirmados por el proveedor. */
  collectedCents: number;
  /** Cobros pendientes vigentes: aún no son dinero y no cuentan para la meta. */
  pendingCents: number;
  remainingCents: number;
  progressPct: number;
  reached: boolean;
  daysLeft: number;
  neededPerDayCents: number;
  /** Cobros de SIMULACIÓN incluidos en collectedCents. */
  simulatedCount: number;
  recommendations: string[];
}

interface GoalRow {
  id: string;
  period: GoalPeriod;
  starts_on: string | Date;
  ends_on: string | Date;
  target_cents: string | number;
}

/** Rango [from, to) del periodo actual, en fechas de calendario CDMX. */
export function goalBounds(period: GoalPeriod, now: Date): { from: string; to: string } {
  const { date: today, weekday } = cdmxParts(now);
  if (period === "day") return { from: today, to: addDays(today, 1) };
  if (period === "week") {
    const monday = addDays(today, -((weekday + 6) % 7));
    return { from: monday, to: addDays(monday, 7) };
  }
  const [y, m] = today.split("-").map(Number) as [number, number];
  const next = m === 12 ? `${y + 1}-01-01` : `${y}-${String(m + 1).padStart(2, "0")}-01`;
  return { from: `${today.slice(0, 8)}01`, to: next };
}

const isoDate = (v: string | Date) => (v instanceof Date ? v.toISOString().slice(0, 10) : String(v).slice(0, 10));
const daysBetween = (from: string, to: string) =>
  Math.round((new Date(`${to}T12:00:00Z`).getTime() - new Date(`${from}T12:00:00Z`).getTime()) / 86_400_000);

export class GoalsService {
  constructor(
    private readonly db: Db,
    private readonly stats: StatsService,
    private readonly audit: AuditService,
  ) {}

  /** Crea o reemplaza la meta del periodo actual. */
  async set(businessId: string, userId: string, period: GoalPeriod, targetCents: number): Promise<GoalProgress> {
    const { from, to } = goalBounds(period, this.stats.clock());
    const [row] = await this.db.query<GoalRow>(
      `INSERT INTO sales_goals (business_id, period, starts_on, ends_on, target_cents, created_by)
       VALUES ($1, $2, $3::date, $4::date, $5, $6)
       ON CONFLICT (business_id, period, starts_on)
       DO UPDATE SET target_cents = EXCLUDED.target_cents, updated_at = now(), created_by = EXCLUDED.created_by
       RETURNING id, period, starts_on, ends_on, target_cents`,
      [businessId, period, from, addDays(to, -1), targetCents, userId],
    );
    await this.audit.record({
      businessId,
      actor: { type: "user", id: userId },
      action: "goal.set",
      entityType: "goal",
      entityId: row!.id,
      details: { period, targetCents, startsOn: from },
    });
    return this.progress(businessId, row!);
  }

  async remove(businessId: string, userId: string, period: GoalPeriod): Promise<void> {
    const { from } = goalBounds(period, this.stats.clock());
    const rows = await this.db.query<{ id: string }>(
      "DELETE FROM sales_goals WHERE business_id = $1 AND period = $2 AND starts_on = $3::date RETURNING id",
      [businessId, period, from],
    );
    if (!rows.length) throw Errors.notFound("Meta");
    await this.audit.record({
      businessId,
      actor: { type: "user", id: userId },
      action: "goal.deleted",
      entityType: "goal",
      entityId: rows[0]!.id,
      details: { period },
    });
  }

  /** Metas vigentes (día, semana y mes actuales) con su avance. */
  async current(businessId: string): Promise<GoalProgress[]> {
    const now = this.stats.clock();
    const out: GoalProgress[] = [];
    for (const period of ["day", "week", "month"] as GoalPeriod[]) {
      const { from } = goalBounds(period, now);
      const [row] = await this.db.query<GoalRow>(
        `SELECT id, period, starts_on, ends_on, target_cents FROM sales_goals
         WHERE business_id = $1 AND period = $2 AND starts_on = $3::date`,
        [businessId, period, from],
      );
      if (row) out.push(await this.progress(businessId, row));
    }
    return out;
  }

  private async progress(businessId: string, row: GoalRow): Promise<GoalProgress> {
    const now = this.stats.clock();
    const today = cdmxParts(now).date;
    const startsOn = isoDate(row.starts_on);
    const endsOn = isoDate(row.ends_on);
    const to = addDays(endsOn, 1);
    const target = Number(row.target_cents);

    const all = await this.stats.payments(businessId);
    const collected = this.stats.totals(this.stats.inRange(all, { from: startsOn, to }));
    const [pending] = await this.db.query<{ cents: number }>(
      `SELECT COALESCE(sum(amount_cents), 0)::float8 AS cents FROM charges
       WHERE business_id = $1 AND status = 'PENDING'
         AND (expires_at IS NULL OR expires_at > now())
         AND created_at >= ($2::date)::timestamp AT TIME ZONE '${TZ}'
         AND created_at <  ($3::date)::timestamp AT TIME ZONE '${TZ}'`,
      [businessId, startsOn, to],
    );

    const remaining = Math.max(0, target - collected.totalCents);
    const daysLeft = Math.max(0, daysBetween(today, to));
    const neededPerDay = daysLeft > 0 ? Math.ceil(remaining / daysLeft) : remaining;
    const progressPct = Math.min(999, Math.round((collected.totalCents / target) * 1000) / 10);

    return {
      id: row.id,
      period: row.period,
      label: GOAL_LABELS[row.period],
      startsOn,
      endsOn,
      targetCents: target,
      collectedCents: collected.totalCents,
      pendingCents: Number(pending?.cents ?? 0),
      remainingCents: remaining,
      progressPct,
      reached: collected.totalCents >= target,
      daysLeft,
      neededPerDayCents: neededPerDay,
      simulatedCount: collected.simulatedCount,
      recommendations: this.recommend(all, { today, to, remaining, daysLeft, neededPerDay, target, collected: collected.totalCents, pending: Number(pending?.cents ?? 0), period: row.period }),
    };
  }

  /** Recomendaciones calculadas con el historial real. Si faltan datos, lo dice. */
  private recommend(
    all: Awaited<ReturnType<StatsService["payments"]>>,
    g: { today: string; to: string; remaining: number; daysLeft: number; neededPerDay: number; target: number; collected: number; pending: number; period: GoalPeriod },
  ): string[] {
    const out: string[] = [];
    if (g.remaining === 0) {
      const extra = g.collected - g.target;
      out.push(extra > 0 ? `Meta cumplida: la superaste por ${formatMxn(extra)}.` : "Meta cumplida.");
      return out;
    }
    out.push(
      g.daysLeft > 1
        ? `Te faltan ${formatMxn(g.remaining)}: ${formatMxn(g.neededPerDay)} por día en los ${g.daysLeft} días que quedan.`
        : `Te faltan ${formatMxn(g.remaining)} para cerrar el día.`,
    );
    if (g.pending > 0) {
      out.push(`Tienes ${formatMxn(g.pending)} en cobros pendientes. No cuentan hasta que el cliente pague.`);
    }

    // Historial de los 28 días anteriores a hoy.
    const histRange = { from: addDays(g.today, -28), to: g.today };
    const hist = this.stats.inRange(all, histRange);
    const activeDays = new Set(hist.map((p) => cdmxParts(new Date(p.paid_at)).date)).size;
    if (activeDays < 7) {
      out.push("Aún no tengo suficiente historial (7 días con ventas en las últimas 4 semanas) para comparar con tu ritmo.");
      return out;
    }
    const histTotal = hist.reduce((s, p) => s + p.amount_cents, 0);
    const avgDaily = Math.round(histTotal / 28);
    if (g.daysLeft > 0) {
      if (avgDaily >= g.neededPerDay) {
        out.push(`Vas a buen ritmo: vendes en promedio ${formatMxn(avgDaily)} por día y necesitas ${formatMxn(g.neededPerDay)}.`);
      } else if (avgDaily > 0) {
        const gap = Math.round(((g.neededPerDay - avgDaily) / avgDaily) * 100);
        out.push(`Necesitas vender ${gap}% más que tu promedio diario de ${formatMxn(avgDaily)}.`);
      }
    }
    const avgTicket = hist.length ? Math.round(histTotal / hist.length) : 0;
    if (avgTicket > 0 && hist.length >= 5) {
      const sales = Math.ceil(g.remaining / avgTicket);
      out.push(`Equivale a unas ${sales} ${sales === 1 ? "venta" : "ventas"} con tu ticket promedio de ${formatMxn(avgTicket)}.`);
    }

    // Mejor día de la semana entre los que quedan del periodo.
    if (g.period !== "day" && g.daysLeft > 1 && hist.length >= 20) {
      const byWd = Array.from({ length: 7 }, () => ({ total: 0, days: new Set<string>() }));
      for (const p of hist) {
        const { weekday, date } = cdmxParts(new Date(p.paid_at));
        byWd[weekday]!.total += p.amount_cents;
        byWd[weekday]!.days.add(date);
      }
      const remainingWeekdays = new Set<number>();
      for (let d = g.today; d < g.to; d = addDays(d, 1)) remainingWeekdays.add(new Date(`${d}T12:00:00Z`).getUTCDay());
      const best = [...remainingWeekdays]
        .map((wd) => ({ wd, avg: byWd[wd]!.days.size >= 2 ? byWd[wd]!.total / 4 : 0 }))
        .sort((a, b) => b.avg - a.avg)[0];
      if (best && best.avg > avgDaily * 1.15) {
        out.push(`Aprovecha el ${WEEKDAYS[best.wd]}: suele ser tu mejor día restante (${formatMxn(Math.round(best.avg))} en promedio).`);
      }
    }
    return out;
  }
}
