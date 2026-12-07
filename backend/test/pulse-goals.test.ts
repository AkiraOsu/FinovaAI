import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { goalBounds } from "../src/modules/goals/goals.service.js";
import { auth, makeApp, signUpWithBusiness } from "./helpers.js";

/**
 * Reloj fijo: viernes 11 de diciembre de 2026, 14:00 en la Ciudad de México (20:00 UTC).
 * Historial sembrado durante 8 semanas:
 *   - todos los días: 2 ventas de $100 (10:00 y 13:00)
 *   - viernes: 4 ventas extra de $200 a las 12:00
 *   - hoy: 3 ventas de $150 (9:00, 10:00, 11:00)
 */
const NOW = new Date("2026-12-11T20:00:00Z");
const cdmx = (date: string, hour: number) => new Date(`${date}T${String(hour + 6).padStart(2, "0")}:00:00Z`);
const day = (offset: number) => {
  const d = new Date("2026-12-11T12:00:00Z");
  d.setUTCDate(d.getUTCDate() + offset);
  return d.toISOString().slice(0, 10);
};

let t: Awaited<ReturnType<typeof makeApp>>;
let token: string;
let businessId: string;
let seq = 0;

async function sale(paidAt: Date, amountCents: number, concept = "Venta") {
  seq += 1;
  const [c] = await t.db.query<{ id: string }>(
    `INSERT INTO charges (business_id, amount_cents, concept, status, provider, is_simulated, provider_qr_id, qr_string, num_ref, paid_at, created_at)
     VALUES ($1, $2, $3, 'SUCCEEDED', 'pey', false, $4, 'qr', '1', $5, $5) RETURNING id`,
    [businessId, amountCents, concept, `IDC-SEED-${seq}`, paidAt],
  );
  await t.db.query(
    `INSERT INTO payments (business_id, charge_id, provider, provider_transaction_id, amount_cents, is_simulated, paid_at)
     VALUES ($1, $2, 'pey', $3, $4, false, $5)`,
    [businessId, c!.id, `TX-SEED-${seq}`, amountCents, paidAt],
  );
}

beforeAll(async () => {
  t = await makeApp({}, { now: () => NOW });
  const s = await signUpWithBusiness(t.app, "Cafetería Pulso");
  token = s.token;
  businessId = s.business.id;
  for (let offset = -56; offset <= -1; offset++) {
    const date = day(offset);
    await sale(cdmx(date, 10), 10000);
    await sale(cdmx(date, 13), 10000);
    if (new Date(`${date}T12:00:00Z`).getUTCDay() === 5) {
      for (let i = 0; i < 4; i++) await sale(cdmx(date, 12), 20000, "Pastel");
    }
  }
  for (const h of [9, 10, 11]) await sale(cdmx(day(0), h), 15000);
  // Cobro pendiente de hoy: no es dinero todavía.
  await t.db.query(
    `INSERT INTO charges (business_id, amount_cents, concept, status, provider, is_simulated, provider_qr_id, qr_string, num_ref, created_at, expires_at)
     VALUES ($1, 30000, 'Pendiente', 'PENDING', 'pey', false, 'IDC-PEND', 'qr', '2', $2, '2099-01-01T00:00:00Z')`,
    [businessId, cdmx(day(0), 13)],
  );
});
afterAll(async () => t.close());

describe("Business Pulse con datos reales", () => {
  it("resume el día contra el mismo día de la semana pasada", async () => {
    const res = await t.app.inject({ method: "GET", url: "/v1/insights/pulse", headers: auth(token) });
    expect(res.statusCode).toBe(200);
    const p = res.json();
    expect(p.today).toMatchObject({ count: 3, totalCents: 45000, averageTicketCents: 15000 });
    // Viernes 4 de diciembre hasta las 14:00: 2 × $100 + 4 × $200.
    expect(p.sameDayLastWeek.totalCents).toBe(100000);
    expect(p.todayChangePct).toBe(-55);
    expect(p.headline).toBe(
      "Hoy realizaste 3 transacciones. Tu importe promedio por operación fue de $150.00. Tus ventas bajaron 55% respecto al mismo día de la semana pasada a esta hora.",
    );
  });

  it("cada insight trae su evidencia", async () => {
    const p = (await t.app.inject({ method: "GET", url: "/v1/insights/pulse", headers: auth(token) })).json();
    const byId = Object.fromEntries(p.insights.map((i: { id: string }) => [i.id, i]));
    expect(byId.best_weekday.text).toMatch(/viernes/);
    expect(byId.best_weekday.evidence.weekday).toBe("viernes");
    expect(byId.peak_hour.evidence.hour).toBe(10); // 10:00 tiene ventas diarias y las de hoy
    expect(byId.quiet_window).toBeDefined();
    expect(byId.unusual_drop.tone).toBe("warning");
    expect(byId.unusual_drop.evidence).toMatchObject({ todayCents: 45000, typicalCents: 100000 });
  });

  it("sin historial lo dice en vez de inventar", async () => {
    const fresh = await signUpWithBusiness(t.app, "Nuevo");
    const p = (await t.app.inject({ method: "GET", url: "/v1/insights/pulse", headers: auth(fresh.token) })).json();
    expect(p.hasData).toBe(false);
    expect(p.insights).toHaveLength(0);
    expect(p.needsMoreData.length).toBeGreaterThan(0);
    expect(p.headline).toBe("Hoy aún no registras ventas.");
  });
});

describe("Smart Goals", () => {
  it("semana de lunes a domingo y mes calendario en CDMX", () => {
    expect(goalBounds("week", NOW)).toEqual({ from: "2026-12-07", to: "2026-12-14" });
    expect(goalBounds("month", NOW)).toEqual({ from: "2026-12-01", to: "2027-01-01" });
    expect(goalBounds("day", NOW)).toEqual({ from: "2026-12-11", to: "2026-12-12" });
  });

  it("mide solo pagos confirmados y separa lo pendiente", async () => {
    const res = await t.app.inject({
      method: "PUT",
      url: "/v1/goals",
      headers: auth(token),
      payload: { period: "week", targetCents: 500000 },
    });
    expect(res.statusCode).toBe(200);
    const g = res.json();
    // Lunes a jueves: 4 × $200. Hoy: $450.
    expect(g.collectedCents).toBe(125000);
    expect(g.pendingCents).toBe(30000);
    expect(g.remainingCents).toBe(375000);
    expect(g.daysLeft).toBe(3);
    expect(g.neededPerDayCents).toBe(125000);
    expect(g.progressPct).toBe(25);
    expect(g.recommendations[0]).toBe("Te faltan $3,750.00: $1,250.00 por día en los 3 días que quedan.");
    expect(g.recommendations.join(" ")).toMatch(/No cuentan hasta que el cliente pague/);
    expect(g.recommendations.join(" ")).toMatch(/promedio diario/);
  });

  it("meta cumplida y borrado", async () => {
    const res = await t.app.inject({ method: "PUT", url: "/v1/goals", headers: auth(token), payload: { period: "day", targetCents: 40000 } });
    expect(res.json()).toMatchObject({ reached: true, remainingCents: 0 });
    expect(res.json().recommendations[0]).toBe("Meta cumplida: la superaste por $50.00.");
    const del = await t.app.inject({ method: "DELETE", url: "/v1/goals/day", headers: auth(token) });
    expect(del.statusCode).toBe(204);
    const list = (await t.app.inject({ method: "GET", url: "/v1/goals", headers: auth(token) })).json();
    expect(list.items.map((g: { period: string }) => g.period)).toEqual(["week"]);
  });

  it("otro negocio no ve mis metas", async () => {
    const other = await signUpWithBusiness(t.app, "Otro");
    const list = (await t.app.inject({ method: "GET", url: "/v1/goals", headers: auth(other.token) })).json();
    expect(list.items).toHaveLength(0);
  });

  it("el asistente básico responde sobre metas y el pulso con cifras reales", async () => {
    const goal = await t.app.inject({ method: "POST", url: "/v1/assistant/messages", headers: auth(token), payload: { question: "¿Cómo voy con mi meta?" } });
    expect(goal.json().text).toMatch(/Meta de esta semana: llevas \$1,250\.00 de \$5,000\.00 \(25%\)/);
    const pulse = await t.app.inject({ method: "POST", url: "/v1/assistant/messages", headers: auth(token), payload: { question: "¿Cómo va mi negocio?" } });
    expect(pulse.json().text).toMatch(/Hoy realizaste 3 transacciones/);
  });
});
