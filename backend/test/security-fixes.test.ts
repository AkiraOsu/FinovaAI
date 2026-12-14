import { Writable } from "node:stream";
import { Webhook } from "standardwebhooks";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { PeyProvider } from "../src/modules/payments/pey.provider.js";
import { TEST_WEBHOOK_SECRET, auth, makeApp, signUpWithBusiness } from "./helpers.js";
import { ProgrammablePey } from "./pey-fake.js";

const KEY = "sk_test_finova";
let pey: ProgrammablePey;
let t: Awaited<ReturnType<typeof makeApp>>;
let token: string;
let logs: string[];
const signer = new Webhook(TEST_WEBHOOK_SECRET);

function signed(event: object, id = `msg_${Math.random().toString(36).slice(2)}`) {
  const raw = JSON.stringify(event);
  const now = new Date();
  return {
    payload: raw,
    headers: {
      "content-type": "application/json",
      "webhook-id": id,
      "webhook-timestamp": String(Math.floor(now.getTime() / 1000)),
      "webhook-signature": signer.sign(id, now, raw),
    },
  };
}

beforeEach(async () => {
  pey = new ProgrammablePey();
  logs = [];
  const stream = new Writable({
    write(chunk, _e, cb) {
      logs.push(String(chunk));
      cb();
    },
  });
  t = await makeApp(
    { PAYMENTS_MODE: "pey", PEY_API_KEY: KEY, PEY_WEBHOOK_SECRET: TEST_WEBHOOK_SECRET },
    { provider: new PeyProvider(KEY, "https://api.pey.mx", pey.fetch), logger: { level: "info", stream } },
  );
  ({ token } = await signUpWithBusiness(t.app));
});
afterEach(async () => t.close());

async function newCharge(amountCents = 5000) {
  const res = await t.app.inject({ method: "POST", url: "/v1/charges", headers: auth(token), payload: { amountCents, concept: "x" } });
  return res.json();
}

describe("correcciones de seguridad", () => {
  it("webhook firmado con codiQrId desconocido y chargeId de otro cobro NO paga ese cobro", async () => {
    const victim = await newCharge(5000);
    const evt = {
      type: "codi.qr.payment_received",
      amount: 50,
      codiQrId: "QR-AJENO-NO-EXISTE",
      datePaid: Math.floor(Date.now() / 1000),
      metadata: { chargeId: victim.id },
      transactionId: "TX-FORGED",
    };
    const res = await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...signed(evt) });
    expect(res.statusCode).toBe(200);
    const d = (await t.app.inject({ method: "GET", url: `/v1/charges/${victim.id}`, headers: auth(token) })).json();
    expect(d.status).toBe("PENDING");
    expect(d.payments).toHaveLength(0);
    expect(logs.join("")).toContain(victim.id);
  });

  it("el respaldo por metadata.chargeId solo vale si el cobro aún no tiene QR registrado", async () => {
    const c = await newCharge(5000);
    await t.db.query("UPDATE charges SET provider_qr_id = NULL WHERE id = $1", [c.id]);
    const evt = {
      type: "codi.qr.payment_received",
      amount: 50,
      codiQrId: "QR-NUEVO",
      datePaid: Math.floor(Date.now() / 1000),
      metadata: { chargeId: c.id },
      transactionId: "TX-OK-FALLBACK",
    };
    await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...signed(evt) });
    const d = (await t.app.inject({ method: "GET", url: `/v1/charges/${c.id}`, headers: auth(token) })).json();
    expect(d.status).toBe("SUCCEEDED");
  });

  it("search numérico enorme no revienta con 500", async () => {
    for (const search of ["99999999999999999999", "21474837", "21474836.48"]) {
      const res = await t.app.inject({ method: "GET", url: `/v1/charges?search=${search}`, headers: auth(token) });
      expect(res.statusCode, search).toBe(200);
    }
  });

  it("el detalle de un fallo de red no llega al cliente, queda en el log del servidor", async () => {
    const prov = new PeyProvider(
      KEY,
      "https://api.pey.mx",
      async () => {
        throw Object.assign(new Error("connect ECONNREFUSED 10.0.0.1:443"), { code: "ECONNREFUSED" });
      },
      { info() {}, warn: (o, m) => logs.push(JSON.stringify(o) + m) },
    );
    const err: any = await prov
      .createQr({ chargeId: "x", amountCents: 100, concept: "x", numRef: "1", expirationSeconds: 600 })
      .catch((e) => e);
    expect(err.statusCode).toBe(502);
    expect(JSON.stringify(err.details ?? {})).not.toMatch(/cause|ECONNREFUSED|10\.0\.0\.1/);
    expect(logs.join("")).toContain("ECONNREFUSED");
    expect(logs.join("")).not.toContain(KEY);
  });
});
