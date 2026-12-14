import { Webhook } from "standardwebhooks";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { ChargeSweeper } from "../src/modules/charges/charge-sweeper.js";
import { PeyProvider } from "../src/modules/payments/pey.provider.js";
import { TEST_WEBHOOK_SECRET, auth, makeApp, signUpWithBusiness } from "./helpers.js";
import { ProgrammablePey } from "./pey-fake.js";

const KEY = "sk_test_finova";
let pey: ProgrammablePey;
let t: Awaited<ReturnType<typeof makeApp>>;
let token: string;

beforeEach(async () => {
  pey = new ProgrammablePey();
  t = await makeApp(
    { PAYMENTS_MODE: "pey", PEY_API_KEY: KEY, PEY_WEBHOOK_SECRET: TEST_WEBHOOK_SECRET },
    { provider: new PeyProvider(KEY, "https://api.pey.mx", pey.fetch) },
  );
  ({ token } = await signUpWithBusiness(t.app));
});
afterEach(() => t.close());

const charge = (payload: object, key?: string) =>
  t.app.inject({ method: "POST", url: "/v1/charges", headers: { ...auth(token), ...(key ? { "idempotency-key": key } : {}) }, payload });
const detail = async (id: string) =>
  (await t.app.inject({ method: "GET", url: `/v1/charges/${id}`, headers: auth(token) })).json();
const sweep = (batchSize = 15) =>
  new ChargeSweeper(t.container.charges, { intervalMs: 120_000, batchSize, lookbackMs: 72 * 3600_000, pauseMs: 0 }).runOnce();

describe("hallazgos de la revisión", () => {
  it("20 intentos fallidos desde otras redes no dejan fuera al dueño de la cuenta", async () => {
    await t.app.inject({ method: "POST", url: "/v1/auth/register", payload: { email: "duena@test.mx", password: "Secreta123", fullName: "Dueña" } });
    const login = (ip: string, password: string) =>
      t.app.inject({ method: "POST", url: "/v1/auth/login", remoteAddress: "10.0.0.1", headers: { "x-forwarded-for": ip }, payload: { email: "duena@test.mx", password } });
    for (let i = 1; i <= 25; i++) await login(`203.0.113.${i}`, "mala");
    expect((await login("198.51.100.4", "Secreta123")).statusCode).toBe(200);
  });

  it("un pago parcial vencido sigue en el barrido hasta completar el monto", async () => {
    const c = (await charge({ amountCents: 10000 })).json();
    pey.pay(c.providerQrId, "TX-60", 60);
    await t.db.query("UPDATE charges SET expires_at = now() - interval '1 minute', last_reconciled_at = NULL WHERE id = $1", [c.id]);
    const expired = await detail(c.id);
    expect([expired.status, expired.statusReason]).toEqual(["CANCELLED", "partial_payment"]);
    pey.pay(c.providerQrId, "TX-40", 40);
    await t.db.query("UPDATE charges SET last_reconciled_at = NULL WHERE id = $1", [c.id]);
    await sweep();
    expect((await detail(c.id)).status).toBe("SUCCEEDED");
  });

  it("el barrido atiende los cobros pendientes antes que los cancelados", async () => {
    const old = (await charge({ amountCents: 100 })).json();
    await t.app.inject({ method: "POST", url: `/v1/charges/${old.id}/cancel`, headers: auth(token) });
    await t.db.query("UPDATE charges SET last_reconciled_at = NULL WHERE id = $1", [old.id]);
    const open = (await charge({ amountCents: 200 })).json();
    await t.db.query("UPDATE charges SET last_reconciled_at = now() - interval '2 minutes' WHERE id = $1", [open.id]);
    pey.pay(open.providerQrId, "TX-OPEN", 2);
    await sweep(1);
    const [row] = await t.db.query<{ status: string }>("SELECT status FROM charges WHERE id = $1", [open.id]);
    expect(row!.status).toBe("SUCCEEDED");
  });

  it("la misma Idempotency-Key con otro monto responde 409, en serie y en paralelo", async () => {
    pey.createDelayMs = 20;
    const [a, b] = await Promise.all([charge({ amountCents: 10000 }, "llave-repetida-1"), charge({ amountCents: 500000 }, "llave-repetida-1")]);
    expect([a.statusCode, b.statusCode]).toEqual([201, 409]);
    expect((await charge({ amountCents: 1 }, "llave-repetida-1")).json().error.code).toBe("IDEMPOTENCY_KEY_REUSED");
    expect((await charge({ amountCents: 10000 }, "llave-repetida-1")).statusCode).toBe(200);
  });

  it("un webhook firmado con un chargeId que no es UUID no responde 500", async () => {
    const raw = JSON.stringify({ type: "codi.qr.payment_received", amount: 1, codiQrId: "OTRO", transactionId: "TX-X", metadata: { chargeId: "abc" } });
    const now = new Date();
    const res = await t.app.inject({
      method: "POST",
      url: "/v1/webhooks/pey",
      payload: raw,
      headers: {
        "content-type": "application/json",
        "webhook-id": "msg_no_uuid",
        "webhook-timestamp": String(Math.floor(now.getTime() / 1000)),
        "webhook-signature": new Webhook(TEST_WEBHOOK_SECRET).sign("msg_no_uuid", now, raw),
      },
    });
    expect(res.statusCode).toBe(200);
  });
});
