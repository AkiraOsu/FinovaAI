import { loadEnv } from "../config/env.js";
import { createDb } from "./db.js";
import { migrate } from "./migrations.js";

const env = loadEnv();
const db = await createDb({ databaseUrl: env.DATABASE_URL, pgliteDir: env.PGLITE_DIR });
const applied = await migrate(db);
console.log(applied.length ? `Migraciones aplicadas: ${applied.join(", ")}` : "La base de datos ya está al día");
await db.close();
