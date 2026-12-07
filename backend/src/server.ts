import { buildApp } from "./app.js";
import { loadEnv } from "./config/env.js";
import { createDb } from "./db/db.js";
import { migrate } from "./db/migrations.js";

const env = loadEnv();
const db = await createDb({ databaseUrl: env.DATABASE_URL, pgliteDir: env.PGLITE_DIR });
const applied = await migrate(db);
const { app } = await buildApp(env, db);

if (applied.length) app.log.info({ applied }, "Migraciones aplicadas");
app.log.info(
  { paymentsMode: env.PAYMENTS_MODE, database: db.kind },
  env.PAYMENTS_MODE === "simulation"
    ? "Modo SIMULACIÓN: los cobros NO mueven dinero real"
    : "Modo Pey: los cobros generan QR CoDi reales",
);

const shutdown = async () => {
  await app.close();
  await db.close();
  process.exit(0);
};
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);

await app.listen({ port: env.PORT, host: env.HOST });
