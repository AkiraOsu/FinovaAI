import type { FastifyInstance } from "fastify";
import { buildApp } from "../src/app.js";
import { loadEnv } from "../src/config/env.js";
import type { ContainerOverrides } from "../src/container.js";
import { createDb } from "../src/db/db.js";
import { migrate } from "../src/db/migrations.js";

export const TEST_WEBHOOK_SECRET = `whsec_${Buffer.from("finova-test-secret-0123456789abcdef").toString("base64")}`;

export async function makeApp(envOverrides: Record<string, string> = {}, overrides: ContainerOverrides = {}) {
  const env = loadEnv({
    NODE_ENV: "test",
    JWT_SECRET: "test-secret-test-secret-test-secret-1234",
    PAYMENTS_MODE: "simulation",
    ...envOverrides,
  });
  const db = await createDb({ pgliteDir: "memory" });
  await migrate(db);
  const { app, container } = await buildApp(env, db, {
    logger: false,
    assistantEnabled: false,
    // Las pruebas de cobro no tratan del permiso; las que sí, definen REAL_CHARGES_EMAILS.
    ...("REAL_CHARGES_EMAILS" in envOverrides ? {} : { canChargeReal: () => true }),
    ...overrides,
  });
  await app.ready();
  return { app, container, db, close: async () => (await app.close(), await db.close()) };
}

let counter = 0;

/** Registra un usuario, configura su negocio y devuelve el token. */
export async function signUpWithBusiness(app: FastifyInstance, name = "Café Aurora") {
  counter += 1;
  const res = await app.inject({
    method: "POST",
    url: "/v1/auth/register",
    payload: { email: `user${counter}-${Date.now()}@test.mx`, password: "Secreta123", fullName: "Ana Pérez" },
  });
  if (res.statusCode !== 201) throw new Error(`register ${res.statusCode} ${res.body}`);
  const token = res.json().accessToken as string;
  const biz = await app.inject({
    method: "PUT",
    url: "/v1/business",
    headers: auth(token),
    payload: { name, category: "Cafetería" },
  });
  if (biz.statusCode !== 200) throw new Error(`business ${biz.statusCode} ${biz.body}`);
  return { token, session: res.json(), business: biz.json() };
}

export const auth = (token: string) => ({ authorization: `Bearer ${token}` });
