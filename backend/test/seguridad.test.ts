import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { loadEnv } from "../src/config/env.js";
import { AssistantQuota } from "../src/modules/assistant/assistant-quota.js";
import { LoginThrottle } from "../src/modules/auth/login-throttle.js";
import { SimulatedProvider } from "../src/modules/payments/simulated.provider.js";
import { TEST_WEBHOOK_SECRET, auth, makeApp, signUpWithBusiness } from "./helpers.js";

const CLOUDFLARE = "172.64.10.20";

describe("límites de uso detrás de Render y Cloudflare", () => {
  let t: Awaited<ReturnType<typeof makeApp>>;
  beforeAll(async () => void (t = await makeApp()));
  afterAll(() => t.close());

  const login = (xff: string, i: number) =>
    t.app.inject({
      method: "POST",
      url: "/v1/auth/login",
      remoteAddress: "10.201.0.5",
      headers: { "x-forwarded-for": xff },
      payload: { email: `nadie${i}@test.mx`, password: "x" },
    });

  it("un X-Forwarded-For inventado no estrena contador", async () => {
    const codes: number[] = [];
    for (let i = 0; i < 12; i++) codes.push((await login(`203.0.113.${i}, 198.51.100.9, ${CLOUDFLARE}`, i)).statusCode);
    expect(codes.slice(0, 10).every((c) => c === 401)).toBe(true);
    expect(codes.slice(10)).toEqual([429, 429]);
  });

  it("dos clientes distintos no comparten contador", async () => {
    expect((await login(`198.51.100.77, ${CLOUDFLARE}`, 99)).statusCode).toBe(401);
  });
});

describe("intentos fallidos por cuenta", () => {
  it("bloquea al llegar al tope, se limpia con el acceso correcto y vence", () => {
    let now = 0;
    const th = new LoginThrottle(3, 1000, () => now);
    for (let i = 0; i < 3; i++) th.fail("a@b.mx");
    expect(th.isBlocked("a@b.mx")).toBe(true);
    expect(th.isBlocked("otro@b.mx")).toBe(false);
    now = 1001;
    expect(th.isBlocked("a@b.mx")).toBe(false);
    th.fail("a@b.mx");
    th.clear("a@b.mx");
    expect(th.isBlocked("a@b.mx")).toBe(false);
  });
});

describe("recuperación de contraseña", () => {
  it("no devuelve el código si el servicio es público, aunque falte NODE_ENV=production", async () => {
    const t = await makeApp({ PUBLIC_BASE_URL: "https://finova.example" });
    await t.app.inject({ method: "POST", url: "/v1/auth/register", payload: { email: "ana@test.mx", password: "Secreta123", fullName: "Ana" } });
    const res = await t.app.inject({ method: "POST", url: "/v1/auth/password/forgot", payload: { email: "ana@test.mx" } });
    expect(res.statusCode).toBe(200);
    expect(res.json().devResetToken).toBeUndefined();
    await t.close();
  });
});

describe("tope diario del asistente", () => {
  it("respeta el tope por negocio y el global, y se reinicia al día siguiente", async () => {
    const t = await makeApp();
    let day = new Date("2026-12-14T10:00:00Z");
    const q = new AssistantQuota(t.db, 2, 3, () => day);
    const [a, b] = ["00000000-0000-4000-8000-00000000000a", "00000000-0000-4000-8000-00000000000b"];
    expect([await q.take(a), await q.take(a), await q.take(a)]).toEqual([true, true, false]);
    expect([await q.take(b), await q.take(b)]).toEqual([true, false]);
    day = new Date("2026-12-15T10:00:00Z");
    expect(await q.take(a)).toBe(true);
    await t.close();
  });
});

describe("quién puede generar cobros reales", () => {
  const pey = { PAYMENTS_MODE: "pey", PEY_API_KEY: "sk_test_finova", PEY_WEBHOOK_SECRET: TEST_WEBHOOK_SECRET };
  const provider = new SimulatedProvider(); // Nunca se contacta a Pey en pruebas.

  it("rechaza a un negocio que no está en la lista y acepta al que sí", async () => {
    const t = await makeApp({ ...pey, REAL_CHARGES_EMAILS: " Duena@Test.mx , otra@test.mx" }, { provider });
    const { token } = await signUpWithBusiness(t.app);
    const cobrar = (tok: string) =>
      t.app.inject({ method: "POST", url: "/v1/charges", headers: auth(tok), payload: { amountCents: 1 } });
    const no = await cobrar(token);
    expect(no.statusCode).toBe(403);
    expect(no.json().error.code).toBe("REAL_CHARGES_NOT_ENABLED");

    const r = await t.app.inject({ method: "POST", url: "/v1/auth/register", payload: { email: "duena@test.mx", password: "Secreta123", fullName: "Dueña" } });
    const tok = r.json().accessToken as string;
    await t.app.inject({ method: "PUT", url: "/v1/business", headers: auth(tok), payload: { name: "Café" } });
    expect((await cobrar(tok)).statusCode).toBe(201);
    await t.close();
  });

  it("sin la variable no cobra nadie", () => {
    const env = loadEnv({ JWT_SECRET: "x".repeat(32) });
    expect(env.REAL_CHARGES_EMAILS).toEqual([]);
    expect(env.PAYMENTS_MODE).toBe("simulation");
  });
});
