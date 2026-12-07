import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { amountsInText, moneyToCents, parseIntent } from "../src/modules/smartflow/smartflow.parser.js";
import { SmartFlowService } from "../src/modules/smartflow/smartflow.service.js";
import { auth, makeApp, signUpWithBusiness } from "./helpers.js";

describe("SmartFlow: intérprete de instrucciones", () => {
  it("cobro con total y concepto", () => {
    expect(parseIntent("Cobra 185 pesos por dos cafés y un sándwich")).toEqual({
      kind: "charge",
      amountCents: 18500,
      concept: "Dos cafés y un sándwich",
      items: [],
    });
  });

  it("cobro por artículos con precio: suma en el servidor", () => {
    const r = parseIntent("cóbrale 2 cafés de 45 y un sándwich de 95");
    expect(r).toMatchObject({ kind: "charge", amountCents: 18500, concept: "2 cafés y 1 sándwich" });
  });

  it("total que no cuadra con los artículos: pide aclaración", () => {
    expect(parseIntent("cobra 200 por 2 cafés de 45")).toMatchObject({ kind: "conflict", statedCents: 20000, itemsCents: 9000 });
  });

  it("sin monto no inventa uno", () => {
    expect(parseIntent("Cobra dos cafés")).toMatchObject({ kind: "incomplete", intent: "charge" });
  });

  it("formatos de dinero", () => {
    expect(moneyToCents("1,250.50")).toBe(125050);
    expect(moneyToCents("99,5")).toBe(9950);
    expect(moneyToCents("5", true)).toBe(500000);
    expect(parseIntent("Cobra $1,250.50 de pan dulce")).toMatchObject({ amountCents: 125050, concept: "Pan dulce" });
    expect(amountsInText("quiero vender 20 mil este mes")).toEqual([2000000]);
  });

  it("metas", () => {
    expect(parseIntent("Quiero vender $5,000 esta semana")).toEqual({ kind: "goal", period: "week", targetCents: 500000 });
    expect(parseIntent("mi meta es 20 mil este mes")).toEqual({ kind: "goal", period: "month", targetCents: 2000000 });
    expect(parseIntent("meta de 1500 hoy")).toEqual({ kind: "goal", period: "day", targetCents: 150000 });
  });

  it("las preguntas no son órdenes", () => {
    expect(parseIntent("¿Cuál fue mi último cobro?")).toBeNull();
    expect(parseIntent("¿Cómo voy con mi meta?")).toBeNull();
    expect(parseIntent("¿Cuánto vendí esta semana?")).toBeNull();
  });

  it("una propuesta de la IA con un precio que el comerciante no dijo se rechaza", () => {
    const sf = new SmartFlowService({ record: async () => {} } as never);
    const msg = "cobra dos cafés y un sándwich de 95";
    expect(
      sf.fromModel(msg, { kind: "charge", concept: "Cafés y sándwich", items: [{ description: "café", quantity: 2, unitPriceMxn: 45 }, { description: "sándwich", quantity: 1, unitPriceMxn: 95 }] }),
    ).toMatchObject({ error: expect.stringContaining("café") });
    expect(sf.fromModel("cobra 185 por dos cafés", { kind: "charge", concept: "Dos cafés", totalMxn: 185 })).toMatchObject({
      kind: "charge",
      amountCents: 18500,
    });
    expect(sf.fromModel("quiero vender mucho esta semana", { kind: "goal", period: "week", targetMxn: 5000 })).toMatchObject({
      error: expect.any(String),
    });
  });
});

let t: Awaited<ReturnType<typeof makeApp>>;
let token: string;
beforeAll(async () => {
  t = await makeApp();
  ({ token } = await signUpWithBusiness(t.app));
});
afterAll(async () => t.close());

const ask = (question: string, tk = token) =>
  t.app.inject({ method: "POST", url: "/v1/assistant/messages", headers: auth(tk), payload: { question } });

describe("SmartFlow en el asistente", () => {
  it("propone el cobro y NO lo crea hasta que el comerciante confirma", async () => {
    const res = await ask("Cobra 185 pesos por dos cafés y un sándwich");
    expect(res.statusCode).toBe(200);
    const [proposal] = res.json().proposals;
    expect(proposal).toMatchObject({ kind: "charge", amountCents: 18500, concept: "Dos cafés y un sándwich" });
    expect(res.json().text).toMatch(/Confírmalo/);

    const before = await t.app.inject({ method: "GET", url: "/v1/charges", headers: auth(token) });
    expect(before.json().items).toHaveLength(0);

    // Confirmación del comerciante: la app usa el id de la propuesta como Idempotency-Key.
    const confirm = () =>
      t.app.inject({
        method: "POST",
        url: "/v1/charges",
        headers: { ...auth(token), "idempotency-key": proposal.id },
        payload: { amountCents: proposal.amountCents, concept: proposal.concept, source: "smartflow", proposalId: proposal.id },
      });
    const first = await confirm();
    expect(first.statusCode).toBe(201);
    expect(first.json().source).toBe("smartflow");
    const second = await confirm();
    expect(second.json().id).toBe(first.json().id);

    const audit = await t.app.inject({ method: "GET", url: `/v1/charges/${first.json().id}/audit`, headers: auth(token) });
    const created = audit.json().items.find((a: { action: string }) => a.action === "charge.created");
    expect(created.actorType).toBe("user");
    expect(created.details.proposalId).toBe(proposal.id);
  });

  it("propone una meta y la guarda solo al confirmar", async () => {
    const res = await ask("Quiero vender $5,000 esta semana");
    const [proposal] = res.json().proposals;
    expect(proposal).toMatchObject({ kind: "goal", period: "week", targetCents: 500000 });
    expect((await t.app.inject({ method: "GET", url: "/v1/goals", headers: auth(token) })).json().items).toHaveLength(0);

    const saved = await t.app.inject({
      method: "PUT",
      url: "/v1/goals",
      headers: auth(token),
      payload: { period: proposal.period, targetCents: proposal.targetCents },
    });
    expect(saved.statusCode).toBe(200);
    expect(saved.json()).toMatchObject({ period: "week", targetCents: 500000, collectedCents: 0, reached: false });
  });

  it("si falta el monto lo pregunta", async () => {
    const res = await ask("Cobra unos tacos");
    expect(res.json().proposals).toHaveLength(0);
    expect(res.json().text).toMatch(/De cuánto/);
  });

  it("endpoint directo de interpretación", async () => {
    const res = await t.app.inject({
      method: "POST",
      url: "/v1/smartflow/interpret",
      headers: auth(token),
      payload: { text: "cobra 3 tacos de 25" },
    });
    expect(res.json()).toMatchObject({ status: "proposal", proposal: { amountCents: 7500, concept: "3 tacos" } });
  });
});
