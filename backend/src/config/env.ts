import { z } from "zod";

const emptyToUndefined = (v: unknown) => (typeof v === "string" && v.trim() === "" ? undefined : v);

const EnvSchema = z
  .object({
    NODE_ENV: z.enum(["development", "test", "production"]).default("development"),
    PORT: z.coerce.number().int().positive().default(8080),
    HOST: z.string().default("0.0.0.0"),
    PUBLIC_BASE_URL: z.string().url().default("http://localhost:8080"),
    DATABASE_URL: z.preprocess(emptyToUndefined, z.string().optional()),
    PGLITE_DIR: z.string().default("./data/pglite"),
    JWT_SECRET: z.string().min(32, "JWT_SECRET debe tener al menos 32 caracteres"),
    CORS_ORIGINS: z.preprocess(emptyToUndefined, z.string().optional()),

    PAYMENTS_MODE: z.enum(["simulation", "pey"]).default("simulation"),
    PEY_API_KEY: z.preprocess(emptyToUndefined, z.string().optional()),
    PEY_API_BASE_URL: z.string().url().default("https://api.pey.mx"),
    PEY_WEBHOOK_SECRET: z.preprocess(emptyToUndefined, z.string().optional()),
    /** Correos de las cuentas que pueden generar cobros REALES, separados por coma. Vacío: ninguna. */
    REAL_CHARGES_EMAILS: z
      .string()
      .default("")
      .transform((s) => s.split(",").map((e) => e.trim().toLowerCase()).filter(Boolean)),
    CHARGE_EXPIRATION_SECONDS: z.coerce
      .number()
      .int()
      .refine((n) => n === 0 || n >= 360, "Pey exige 0 o un mínimo de 360 segundos")
      .default(600),
    // Barrido de cobros reales (ver ChargeSweeper). Intervalo 0 lo desactiva.
    PEY_SWEEP_INTERVAL_SECONDS: z.coerce.number().int().min(0).default(120),
    PEY_SWEEP_LOOKBACK_HOURS: z.coerce.number().int().min(1).max(720).default(72),
    PEY_SWEEP_BATCH_SIZE: z.coerce.number().int().min(1).max(100).default(15),

    ANTHROPIC_API_KEY: z.preprocess(emptyToUndefined, z.string().optional()),
    ASSISTANT_MODEL: z.string().default("claude-opus-5-5"),
    ASSISTANT_EFFORT: z.enum(["low", "medium", "high", "xhigh", "max"]).default("medium"),
  })
  .superRefine((env, ctx) => {
    if (env.PAYMENTS_MODE === "pey") {
      if (!env.PEY_API_KEY) ctx.addIssue({ code: "custom", path: ["PEY_API_KEY"], message: "Requerida con PAYMENTS_MODE=pey" });
      if (!env.PEY_WEBHOOK_SECRET)
        ctx.addIssue({ code: "custom", path: ["PEY_WEBHOOK_SECRET"], message: "Requerido con PAYMENTS_MODE=pey" });
    }
    if (env.NODE_ENV === "production" && env.PAYMENTS_MODE === "pey") {
      if (!env.PUBLIC_BASE_URL.startsWith("https://")) {
        ctx.addIssue({ code: "custom", path: ["PUBLIC_BASE_URL"], message: "Pey necesita una URL pública con HTTPS para el webhook" });
      }
      if (!env.DATABASE_URL) {
        ctx.addIssue({ code: "custom", path: ["DATABASE_URL"], message: "Los cobros reales necesitan PostgreSQL (por ejemplo Supabase)" });
      }
    }
    if (env.NODE_ENV === "production" && env.JWT_SECRET.startsWith("cambia-este")) {
      ctx.addIssue({ code: "custom", path: ["JWT_SECRET"], message: "Usa un secreto propio en producción" });
    }
  });

export type Env = z.infer<typeof EnvSchema>;

export function loadEnv(source: NodeJS.ProcessEnv = process.env): Env {
  // Render publica la URL HTTPS del servicio en RENDER_EXTERNAL_URL.
  const publicBaseUrl = emptyToUndefined(source.PUBLIC_BASE_URL) ?? emptyToUndefined(source.RENDER_EXTERNAL_URL);
  const parsed = EnvSchema.safeParse({ ...source, PUBLIC_BASE_URL: publicBaseUrl });
  if (!parsed.success) {
    const lines = parsed.error.issues.map((i) => `  • ${i.path.join(".")}: ${i.message}`).join("\n");
    throw new Error(`Configuración inválida:\n${lines}`);
  }
  return parsed.data;
}
