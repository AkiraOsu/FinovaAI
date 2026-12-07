import { Webhook } from "standardwebhooks";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { PeyProvider } from "../src/modules/payments/pey.provider.js";
import { TEST_WEBHOOK_SECRET, auth, makeApp, signUpWithBusiness } from "./helpers.js";

/**
 * Simula la API de Pey con las formas documentadas en https://docs.pey.mx/openapi.json.
 * No hay sandbox público de Pey; estas pruebas verifican que FINOVA habla el contrato documentado.
 */
class FakePey {
  calls: { method: string; url: string; headers: Record<string, string>; body?: any }[] = [];
  paid = new Map<string, { id: string; amount: number; datePaid: number }[]>();
  private n = 0;

  fetch: typeof fetch = async (input, init) => {
    const url = String(input);
    const headers = Object.fromEntries(Object.entries((init?.headers ?? {}) as Record<string, string>));
    const body = init?.body ? JSON.parse(String(init.body)) : undefined;
    this.calls.push({ method: init?.method ?? "GET", url, headers, body });
    if (headers.Authorization !== "Bearer sk_test_finova") {
      return json(401, { error: { message: "Unauthorized", type: "UNAUTHORIZED", requestId: "req_1" } });
    }
    if (url.endsWith("/codi/qr") && init?.method === "POST") {
      if (body.amount <= 0) return json(400, { error: { message: "bad", type: "INVALID_AMOUNT", requestId: "req_2" } });
      this.n += 1;
      return json(201, { id: `IDC${String(this.n).padStart(20, "0")}`, qrString: `{"TYP":19,"v":{"DEV":"x"},"ic":{"IDC":"${this.n}"}}` });
    }
    const m = url.match(/\/transaction\/codi\/qr\/([^?]+)/);
    if (m) {
      const items = (this.paid.get(decodeURIComponent(m[1]!)) ?? []).map((p) => ({
        id: p.id,
        status: "PAID",
        amount: p.amount,
        currency: "MXN",
        dateCreated: p.datePaid,
        datePaid: p.datePaid,
      }));
      return json(200, { items, nextToken: null });
    }
    return json(404, { error: { message: "Not found", type: "NOT_FOUND", requestId: "req_3" } });
  };
}

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

const signer = new Webhook(TEST_WEBHOOK_SECRET);
function signed(event: object, id = `msg_${Math.random().toString(36).slice(2)}`, secret = signer) {
  const raw = JSON.stringify(event);
  const now = new Date();
  return {
    payload: raw,
    headers: {
      "content-type": "application/json",
      "webhook-id": id,
      "webhook-timestamp": String(Math.floor(now.getTime() / 1000)),
      "webhook-signature": secret.sign(id, now, raw),
    },
  };
}

const paymentEvent = (codiQrId: string, transactionId: string, amount: number, chargeId?: string) => ({
  type: "codi.qr.payment_received",
  amount,
  apiKeyId: "01KEY",
  bankAccountId: "01BANK",
  codiQrId,
  concept: "Prueba",
  datePaid: Math.floor(Date.now() / 1000),
  metadata: chargeId ? { chargeId } : {},
  numRef: "1234567",
  transactionId,
});

let t: Awaited<ReturnType<typeof makeApp>>;
let token: string;
const pey = new FakePey();

beforeAll(async () => {
  t = await makeApp(
    { PAYMENTS_MODE: "pey", PEY_API_KEY: "sk_test_finova", PEY_WEBHOOK_SECRET: TEST_WEBHOOK_SECRET },
    { provider: new PeyProvider("sk_test_finova", "https://api.pey.mx", pey.fetch) },
  );
  ({ token } = await signUpWithBusiness(t.app));
});
afterAll(async () => t.close());

async function newCharge(amountCents: number, concept = "Prueba Pey") {
  const res = await t.app.inject({ method: "POST", url: "/v1/charges", headers: auth(token), payload: { amountCents, concept } });
  expect(res.statusCode).toBe(201);
  return res.json();
}

describe("integración Pey (contrato documentado)", () => {
  it("crea el QR CoDi con el cuerpo que exige Pey y la API key solo en el backend", async () => {
    const charge = await newCharge(10250, "Tacos al pastor y agua de horchata");
    const call = pey.calls.at(-1)!;
    expect(call.url).toBe("https://api.pey.mx/codi/qr");
    expect(call.body.amount).toBe(102.5);
    expect(call.body.concept.length).toBeLessThanOrEqual(40);
    expect(call.body.expiration).toBe(600);
    expect(call.body.numRef).toMatch(/^[0-9]{1,7}$/);
    expect(call.body.metadata.chargeId).toBe(charge.id);
    expect(charge.isSimulated).toBe(false);
    expect(charge.providerQrId).toMatch(/^IDC/);
    expect(JSON.stringify(charge)).not.toContain("sk_test_finova");
  });

  it("webhook firmado confirma el pago; repetido no duplica la venta", async () => {
    const charge = await newCharge(5000);
    const event = paymentEvent(charge.providerQrId, "TX-0001", 50);
    const first = signed(event, "msg_fixed_1");
    const r1 = await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...first });
    expect(r1.statusCode).toBe(200);

    // Mismo evento reenviado por Pey (mismo webhook-id).
    const r2 = await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...signed(event, "msg_fixed_1") });
    expect(r2.statusCode).toBe(200);
    // Misma transacción con otro webhook-id.
    const r3 = await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...signed(event) });
    expect(r3.statusCode).toBe(200);

    const detail = (await t.app.inject({ method: "GET", url: `/v1/charges/${charge.id}`, headers: auth(token) })).json();
    expect(detail.status).toBe("SUCCEEDED");
    expect(detail.payments).toHaveLength(1);
    expect(detail.payments[0].providerTransactionId).toBe("TX-0001");
  });

  it("rechaza webhooks sin firma válida y no cambia el cobro", async () => {
    const charge = await newCharge(3000);
    const forged = signed(paymentEvent(charge.providerQrId, "TX-FAKE", 30), "msg_forged", new Webhook(`whsec_${Buffer.from("otra-clave-cualquiera-123456").toString("base64")}`));
    const res = await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...forged });
    expect(res.statusCode).toBe(401);

    const noHeaders = await t.app.inject({
      method: "POST",
      url: "/v1/webhooks/pey",
      headers: { "content-type": "application/json" },
      payload: JSON.stringify(paymentEvent(charge.providerQrId, "TX-FAKE2", 30)),
    });
    expect(noHeaders.statusCode).toBe(401);

    const detail = (await t.app.inject({ method: "GET", url: `/v1/charges/${charge.id}`, headers: auth(token) })).json();
    expect(detail.status).toBe("PENDING");
    expect(detail.payments).toHaveLength(0);
  });

  it("si el webhook no llega, la conciliación con GET /transaction/codi/qr/{id} registra el pago", async () => {
    const charge = await newCharge(1999);
    pey.paid.set(charge.providerQrId, [{ id: "TX-RECON", amount: 19.99, datePaid: Math.floor(Date.now() / 1000) }]);
    const detail = (await t.app.inject({ method: "GET", url: `/v1/charges/${charge.id}`, headers: auth(token) })).json();
    expect(detail.status).toBe("SUCCEEDED");
    expect(detail.payments[0].providerTransactionId).toBe("TX-RECON");

    // El webhook tardío de la misma transacción no duplica.
    await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...signed(paymentEvent(charge.providerQrId, "TX-RECON", 19.99)) });
    const again = (await t.app.inject({ method: "GET", url: `/v1/charges/${charge.id}`, headers: auth(token) })).json();
    expect(again.payments).toHaveLength(1);
  });

  it("marca pagos de monto distinto y no da por pagado un pago parcial", async () => {
    const charge = await newCharge(10000);
    await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", ...signed(paymentEvent(charge.providerQrId, "TX-PART", 40)) });
    const detail = (await t.app.inject({ method: "GET", url: `/v1/charges/${charge.id}`, headers: auth(token) })).json();
    expect(detail.status).toBe("PENDING");
    expect(detail.statusReason).toBe("partial_payment");
    expect(detail.payments[0].flags).toContain("amount_mismatch");
  });

  it("no permite simular pagos en modo real", async () => {
    const charge = await newCharge(800);
    const res = await t.app.inject({ method: "POST", url: `/v1/charges/${charge.id}/simulate-payment`, headers: auth(token) });
    expect(res.statusCode).toBe(403);
  });

  it("traduce errores de Pey sin filtrar la API key", async () => {
    const bad = new PeyProvider("sk_wrong", "https://api.pey.mx", pey.fetch);
    await expect(
      bad.createQr({ chargeId: "x", amountCents: 100, concept: "x", numRef: "1", expirationSeconds: 600 }),
    ).rejects.toMatchObject({ statusCode: 502, details: { requestId: "req_1" } });
  });
});
