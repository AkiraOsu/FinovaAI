import { Writable } from "node:stream";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { ChargeSweeper } from "../src/modules/charges/charge-sweeper.js";
import { PeyProvider } from "../src/modules/payments/pey.provider.js";
import { auth, makeApp, signUpWithBusiness, TEST_WEBHOOK_SECRET } from "./helpers.js";
import { ProgrammablePey } from "./pey-fake.js";

const KEY = "sk_test_finova";
let pey: ProgrammablePey;
let t: Awaited<ReturnType<typeof makeApp>>;
let token: string;
let logs: string[];

beforeEach(async () => {
  pey = new ProgrammablePey();
  logs = [];
  const stream = new Writable({
    write(chunk, _enc, cb) {
      logs.push(String(chunk));
      cb();
    },
  });
  t = await makeApp(
    { PAYMENTS_MODE: "pey", PEY_API_KEY: KEY, PEY_WEBHOOK_SECRET: TEST_WEBHOOK_SECRET },
    {
      provider: new PeyProvider(KEY, "https://api.pey.mx", pey.fetch),
      logger: { level: "info", stream },
    },
  );
  ({ token } = await signUpWithBusiness(t.app));
});
afterEach(async () => t.close());

async function newCharge(amountCents = 10000, headers: Record<string, string> = {}) {
  const res = await t.app.inject({
    method: "POST",
    url: "/v1/charges",
    headers: { ...auth(token), ...headers },
    payload: { amountCents, concept: "Prueba" },
  });
  expect([200, 201]).toContain(res.statusCode);
  return res.json();
}
const getCharge = async (id: string) =>
  (await t.app.inject({ method: "GET", url: `/v1/charges/${id}`, headers: auth(token) })).json();
const sql = (q: string, p: unknown[] = []) => t.db.query(q, p);
const expireAgo = (id: string, interval: string) =>
  sql(`UPDATE charges SET expires_at = now() - $2::interval, last_reconciled_at = NULL WHERE id = $1`, [id, interval]);

function sweeper(over: Partial<ConstructorParameters<typeof ChargeSweeper>[1]> = {}) {
  return new ChargeSweeper(t.container.charges, {
    intervalMs: 120_000,
    batchSize: 15,
    lookbackMs: 72 * 3600_000,
    pauseMs: 0,
    ...over,
  });
}

describe("vencimiento no es final si Pey no respondió", () => {
  it("get() no vence un cobro real cuando la consulta a Pey falló, y lo registra sin la llave", async () => {
    const c = await newCharge();
    await expireAgo(c.id, "1 minute");
    pey.mode = "down";
    const d = await getCharge(c.id);
    expect(d.status).toBe("PENDING");
    const audit = await sql("SELECT action FROM audit_log WHERE entity_id = $1", [c.id]);
    expect(audit.map((a: any) => a.action)).not.toContain("charge.expired");
    const out = logs.join("");
    expect(out).toContain(c.id);
    expect(out).toContain("req_500");
    expect(out).not.toContain(KEY);
  });

  it("vence cuando una consulta posterior al vencimiento salió bien y no hay pagos", async () => {
    const c = await newCharge();
    await expireAgo(c.id, "1 minute");
    const d = await getCharge(c.id);
    expect(d.status).toBe("CANCELLED");
    expect(d.statusReason).toBe("expired");
  });

  it("si Pey vuelve y hay pago, el cobro queda pagado y no vencido", async () => {
    const c = await newCharge(5000);
    await expireAgo(c.id, "1 minute");
    pey.mode = "down";
    expect((await getCharge(c.id)).status).toBe("PENDING");
    pey.mode = "ok";
    pey.pay(c.providerQrId, "TX-LATE", 50);
    await sql("UPDATE charges SET last_reconciled_at = NULL WHERE id = $1", [c.id]);
    expect((await getCharge(c.id)).status).toBe("SUCCEEDED");
  });

  it("tope: pasada 1 hora sin poder verificar vence como expired_unverified", async () => {
    const c = await newCharge();
    await expireAgo(c.id, "61 minutes");
    pey.mode = "down";
    const d = await getCharge(c.id);
    expect(d.status).toBe("CANCELLED");
    expect(d.statusReason).toBe("expired_unverified");
  });

  it("un cobro vencido sin verificar sigue en el barrido y un pago tardío lo marca pagado", async () => {
    const c = await newCharge(5000);
    await expireAgo(c.id, "2 hours");
    pey.mode = "down";
    expect((await getCharge(c.id)).statusReason).toBe("expired_unverified");
    pey.mode = "ok";
    pey.pay(c.providerQrId, "TX-WAKE", 50);
    await sql("UPDATE charges SET last_reconciled_at = NULL WHERE id = $1", [c.id]);
    await sweeper().runOnce();
    const d = await getCharge(c.id);
    expect(d.status).toBe("SUCCEEDED");
    expect(d.payments[0].flags).toContain("paid_after_cancel");
  });
});

describe("barrido de cobros reales", () => {
  it("recupera un pago de un cobro PENDING cuyo webhook se perdió", async () => {
    const c = await newCharge(2500);
    pey.pay(c.providerQrId, "TX-1", 25);
    const r = await sweeper().runOnce();
    expect(r.status).toBe("ok");
    expect((await getCharge(c.id)).status).toBe("SUCCEEDED");
  });

  it("recupera un pago de un cobro cancelado hace poco sin pagos", async () => {
    const c = await newCharge(2500);
    await t.app.inject({ method: "POST", url: `/v1/charges/${c.id}/cancel`, headers: auth(token) });
    pey.pay(c.providerQrId, "TX-2", 25);
    await sweeper().runOnce();
    const d = await getCharge(c.id);
    expect(d.status).toBe("SUCCEEDED");
    expect(d.payments[0].flags).toContain("paid_after_cancel");
  });

  it("ignora cancelados fuera de la ventana, pagados y simulados", async () => {
    const old = await newCharge(1000);
    await t.app.inject({ method: "POST", url: `/v1/charges/${old.id}/cancel`, headers: auth(token) });
    await sql("UPDATE charges SET updated_at = now() - interval '73 hours' WHERE id = $1", [old.id]);
    const paid = await newCharge(1100);
    await sql("UPDATE charges SET status = 'SUCCEEDED' WHERE id = $1", [paid.id]);
    const sim = await newCharge(1200);
    await sql("UPDATE charges SET provider = 'simulated', is_simulated = true WHERE id = $1", [sim.id]);
    pey.calls.length = 0;
    await sweeper().runOnce();
    expect(pey.count(/GET .*\/transaction\/codi\/qr\//)).toBe(0);
  });

  it("limita cada corrida al tamaño de lote y rota entre cobros", async () => {
    const ids: string[] = [];
    for (let i = 0; i < 5; i++) ids.push((await newCharge(1000 + i)).id);
    pey.calls.length = 0;
    const s = sweeper({ batchSize: 3 });
    await s.runOnce();
    expect(pey.count(/GET .*\/transaction\/codi\/qr\//)).toBe(3);
    await s.runOnce();
    // Los 2 restantes van primero; los 3 ya revisados esperan su espacio de reintento.
    expect(pey.count(/GET .*\/transaction\/codi\/qr\//)).toBe(5);
  });

  it("no consulta de nuevo un cobro revisado hace segundos", async () => {
    await newCharge();
    pey.calls.length = 0;
    const s = sweeper();
    await s.runOnce();
    await s.runOnce();
    expect(pey.count(/GET .*\/transaction\/codi\/qr\//)).toBe(1);
  });

  it("ante CALL_LIMIT_REACHED corta la corrida y espera con retroceso exponencial", async () => {
    for (let i = 0; i < 3; i++) await newCharge(1000 + i);
    pey.mode = "limit";
    pey.calls.length = 0;
    let now = 1_000_000;
    const s = sweeper({ now: () => now });
    const r1 = await s.runOnce();
    expect(r1.status).toBe("aborted");
    expect(pey.calls).toHaveLength(1);
    // Dentro de la espera no se llama a Pey.
    now += 100_000;
    expect((await s.runOnce()).status).toBe("backoff");
    expect(pey.calls).toHaveLength(1);
    // Pasada la espera (2 min) vuelve a intentar y, si falla otra vez, la espera se duplica.
    now += 30_000;
    await s.runOnce();
    expect(pey.calls).toHaveLength(2);
    expect(s.backoffMs).toBe(240_000);
    // Una corrida buena reinicia la espera.
    pey.mode = "ok";
    now += 240_001;
    expect((await s.runOnce()).status).toBe("ok");
    expect(s.backoffMs).toBe(0);
  });

  it("aborta tras 3 fallos seguidos de Pey en vez de recorrer todo el lote", async () => {
    for (let i = 0; i < 6; i++) await newCharge(1000 + i);
    pey.mode = "down";
    pey.calls.length = 0;
    const r = await sweeper().runOnce();
    expect(r.status).toBe("aborted");
    expect(pey.calls).toHaveLength(3);
  });

  it("no corre dos barridos a la vez", async () => {
    for (let i = 0; i < 3; i++) await newCharge(1000 + i);
    pey.calls.length = 0;
    const s = sweeper();
    const [a, b] = await Promise.all([s.runOnce(), s.runOnce()]);
    expect([a.status, b.status].sort()).toEqual(["busy", "ok"]);
    expect(pey.count(/GET .*\/transaction\/codi\/qr\//)).toBe(3);
  });

  it("start() no bloquea y stop() espera la corrida en curso y no programa otra", async () => {
    const c = await newCharge();
    pey.calls.length = 0;
    const s = sweeper({ intervalMs: 10 });
    s.start();
    s.start(); // idempotente
    await s.stop();
    const calls = pey.calls.length;
    await new Promise((r) => setTimeout(r, 60));
    expect(pey.calls.length).toBe(calls);
    expect(calls).toBeLessThanOrEqual(1);
    void c;
  });

  it("start() devuelve de inmediato aunque Pey no responda", async () => {
    await newCharge();
    pey.mode = "ok";
    const slow = new ProgrammablePey();
    const prov = new PeyProvider(KEY, "https://api.pey.mx", () => new Promise(() => {}));
    const s = new ChargeSweeper(
      new (t.container.charges.constructor as any)(t.db, prov, 600, t.container.audit),
      { intervalMs: 1000, batchSize: 5, lookbackMs: 1000, pauseMs: 0 },
    );
    const t0 = Date.now();
    s.start();
    expect(Date.now() - t0).toBeLessThan(50);
    void slow;
    await s.stop({ timeoutMs: 20 });
  });
});

describe("carreras", () => {
  it("dos solicitudes simultáneas con la misma Idempotency-Key crean un solo QR en Pey", async () => {
    pey.createDelayMs = 30;
    const h = { "idempotency-key": "key-concurrente-0001" };
    const [a, b] = await Promise.all([newCharge(3000, h), newCharge(3000, h)]);
    expect(a.id).toBe(b.id);
    expect(pey.count(/POST .*\/codi\/qr$/)).toBe(1);
    const rows = await sql("SELECT count(*)::int AS n FROM charges WHERE idempotency_key = 'key-concurrente-0001'");
    expect((rows[0] as any).n).toBe(1);
  });

  it("pagos parciales que suman el monto completan el cobro", async () => {
    const c = await newCharge(10000);
    pey.pay(c.providerQrId, "TX-A", 40);
    await getCharge(c.id);
    const mid = await getCharge(c.id);
    expect(mid.status).toBe("PENDING");
    expect(mid.paidAt).toBeNull();
    pey.pay(c.providerQrId, "TX-B", 60);
    await sql("UPDATE charges SET last_reconciled_at = NULL WHERE id = $1", [c.id]);
    const done = await getCharge(c.id);
    expect(done.status).toBe("SUCCEEDED");
    expect(done.paidAt).not.toBeNull();
    expect(done.payments).toHaveLength(2);
  });

  it("webhook y conciliación a la vez con la misma transacción registran un solo pago", async () => {
    const c = await newCharge(2000);
    pey.pay(c.providerQrId, "TX-RACE", 20);
    await Promise.all([
      t.container.webhook["process"]({
        type: "codi.qr.payment_received",
        amount: 20,
        codiQrId: c.providerQrId,
        datePaid: Math.floor(Date.now() / 1000),
        transactionId: "TX-RACE",
      } as any),
      getCharge(c.id),
      sweeper().runOnce(),
    ]);
    const rows = await sql("SELECT count(*)::int AS n FROM payments WHERE charge_id = $1", [c.id]);
    expect((rows[0] as any).n).toBe(1);
    expect((await getCharge(c.id)).status).toBe("SUCCEEDED");
  });
});
