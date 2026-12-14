import { buildApp } from "./app.js";
import { loadEnv } from "./config/env.js";
import { createDb } from "./db/db.js";
import { migrate } from "./db/migrations.js";
import { PeyProvider } from "./modules/payments/pey.provider.js";
import { checkPeyApiKeyAtStartup } from "./modules/payments/pey-startup.js";

const env = loadEnv();
const db = await createDb({ databaseUrl: env.DATABASE_URL, pgliteDir: env.PGLITE_DIR });
const applied = await migrate(db);
const { app, container } = await buildApp(env, db);

if (applied.length) app.log.info({ applied }, "Migraciones aplicadas");
app.log.info(
  { paymentsMode: env.PAYMENTS_MODE, database: db.kind },
  env.PAYMENTS_MODE === "simulation"
    ? "Modo SIMULACIÓN: los cobros NO mueven dinero real"
    : "Modo Pey: los cobros generan QR CoDi reales",
);

const shutdown = async () => {
  // Primero el barrido: espera como máximo 5 s a la consulta en curso y no deja temporizadores.
  await container.sweeper?.stop({ timeoutMs: 5000 });
  await app.close();
  await db.close();
  process.exit(0);
};
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);

await app.listen({ port: env.PORT, host: env.HOST });

// Tras escuchar, sin esperar: validar la API key y arrancar el barrido nunca retrasan ni detienen el servidor.
if (env.PAYMENTS_MODE === "pey") {
  void (async () => {
    try {
      if (container.provider instanceof PeyProvider) await checkPeyApiKeyAtStartup(container.provider, app.log);
    } catch (err) {
      app.log.warn({ err: err instanceof Error ? err.message : "error" }, "Falló la comprobación inicial de Pey");
    }
    container.sweeper?.start();
  })();
}
