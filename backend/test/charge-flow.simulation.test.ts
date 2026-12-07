import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { auth, makeApp, signUpWithBusiness } from "./helpers.js";

let t: Awaited<ReturnType<typeof makeApp>>;
let token: string;
beforeAll(async () => {
  t = await makeApp();
  ({ token } = await signUpWithBusiness(t.app));
});
afterAll(async () => t.close());

describe("flujo de cobro en modo SIMULACIÓN", () => {
  it("monto → QR → pago → confirmación → venta registrada una sola vez", async () => {
    const config = await t.app.inject({ method: "GET", url: "/v1/config" });
    expect(config.json().isSimulation).toBe(true);

    const created = await t.app.inject({
      method: "POST",
      url: "/v1/charges",
      headers: { ...auth(token), "idempotency-key": "cobro-abc-12345" },
      payload: { amountCents: 25050, concept: "Café y pan" },
    });
    expect(created.statusCode).toBe(201);
    const charge = created.json();
    expect(charge.status).toBe("PENDING");
    expect(charge.isSimulated).toBe(true);
    expect(charge.qrString).toMatch(/^FINOVA-SIMULACION\|NO-ES-UN-COBRO-REAL/);

    const paid = await t.app.inject({
      method: "POST",
      url: `/v1/charges/${charge.id}/simulate-payment`,
      headers: auth(token),
    });
    expect(paid.statusCode).toBe(200);
    expect(paid.json().status).toBe("SUCCEEDED");
    expect(paid.json().payments).toHaveLength(1);
    expect(paid.json().payments[0].amountCents).toBe(25050);
    expect(paid.json().payments[0].isSimulated).toBe(true);

    const again = await t.app.inject({
      method: "POST",
      url: `/v1/charges/${charge.id}/simulate-payment`,
      headers: auth(token),
    });
    expect(again.statusCode).toBe(409);

    const overview = await t.app.inject({ method: "GET", url: "/v1/stats/overview", headers: auth(token) });
    expect(overview.json().today.totalCents).toBe(25050);
    expect(overview.json().today.count).toBe(1);
    expect(overview.json().today.simulatedCount).toBe(1);
  });

  it("reintentar con la misma Idempotency-Key no crea otro cobro", async () => {
    const send = () =>
      t.app.inject({
        method: "POST",
        url: "/v1/charges",
        headers: { ...auth(token), "idempotency-key": "reintento-0001" },
        payload: { amountCents: 1000, concept: "Agua" },
      });
    const [a, b] = await Promise.all([send(), send()]);
    expect(a.json().id).toBe(b.json().id);
    const list = await t.app.inject({ method: "GET", url: "/v1/charges?search=agua", headers: auth(token) });
    expect(list.json().items).toHaveLength(1);
  });

  it("valida el monto en el backend", async () => {
    for (const amountCents of [0, -5, 12.5, 999_999_999]) {
      const res = await t.app.inject({
        method: "POST",
        url: "/v1/charges",
        headers: auth(token),
        payload: { amountCents, concept: "x" },
      });
      expect(res.statusCode).toBe(400);
    }
  });

  it("cancelar deja el cobro como CANCELLED y ya no acepta pago simulado", async () => {
    const c = (
      await t.app.inject({ method: "POST", url: "/v1/charges", headers: auth(token), payload: { amountCents: 500 } })
    ).json();
    const cancel = await t.app.inject({ method: "POST", url: `/v1/charges/${c.id}/cancel`, headers: auth(token) });
    expect(cancel.json().status).toBe("CANCELLED");
    expect(cancel.json().statusReason).toBe("cancelled_by_user");
    const pay = await t.app.inject({ method: "POST", url: `/v1/charges/${c.id}/simulate-payment`, headers: auth(token) });
    expect(pay.statusCode).toBe(409);
  });

  it("otro negocio no puede ver ni pagar mis cobros", async () => {
    const mine = (
      await t.app.inject({ method: "POST", url: "/v1/charges", headers: auth(token), payload: { amountCents: 700 } })
    ).json();
    const other = await signUpWithBusiness(t.app, "Tienda Norte");
    const get = await t.app.inject({ method: "GET", url: `/v1/charges/${mine.id}`, headers: auth(other.token) });
    expect(get.statusCode).toBe(404);
    const pay = await t.app.inject({
      method: "POST",
      url: `/v1/charges/${mine.id}/simulate-payment`,
      headers: auth(other.token),
    });
    expect(pay.statusCode).toBe(404);
    const list = await t.app.inject({ method: "GET", url: "/v1/charges", headers: auth(other.token) });
    expect(list.json().items).toHaveLength(0);
  });

  it("el webhook público de Pey no existe en simulación", async () => {
    const res = await t.app.inject({ method: "POST", url: "/v1/webhooks/pey", payload: {} });
    expect(res.statusCode).toBe(404);
  });

  it("el asistente básico responde con datos reales y no inventa", async () => {
    const res = await t.app.inject({
      method: "POST",
      url: "/v1/assistant/messages",
      headers: auth(token),
      payload: { question: "¿Cuánto vendí hoy?" },
    });
    expect(res.statusCode).toBe(200);
    const body = res.json();
    expect(body.source).toBe("rules");
    expect(body.text).toContain("250.50");
    expect(body.text).toContain("SIMULACIÓN");

    const fresh = await signUpWithBusiness(t.app, "Sin ventas");
    const empty = await t.app.inject({
      method: "POST",
      url: "/v1/assistant/messages",
      headers: auth(fresh.token),
      payload: { question: "¿Cuánto vendí esta semana?" },
    });
    expect(empty.json().hasData).toBe(false);
    expect(empty.json().text).toMatch(/Aún no tengo ventas/);
  });
});
