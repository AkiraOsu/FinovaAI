import cors from "@fastify/cors";
import rateLimit from "@fastify/rate-limit";
import Fastify, { type FastifyError, type FastifyServerOptions } from "fastify";
import { ZodError } from "zod";
import type { Env } from "./config/env.js";
import { type Container, type ContainerOverrides, buildContainer } from "./container.js";
import type { Db } from "./db/db.js";
import { TRUSTED_PROXIES } from "./http/trusted-proxies.js";
import { AppError } from "./lib/errors.js";
import { authRoutes } from "./routes/auth.routes.js";
import { chargesRoutes } from "./routes/charges.routes.js";
import { insightsRoutes } from "./routes/insights.routes.js";
import { webRoutes } from "./routes/web.routes.js";
import { webhookRoutes } from "./routes/webhooks.routes.js";

export async function buildApp(
  env: Env,
  db: Db,
  overrides: ContainerOverrides & { logger?: FastifyServerOptions["logger"]; webRoot?: string } = {},
) {
  const app = Fastify({
    logger: overrides.logger ?? {
      level: env.NODE_ENV === "production" ? "info" : "debug",
      // Nunca se escriben en logs tokens, contraseñas ni firmas.
      redact: {
        paths: [
          "req.headers.authorization",
          "req.headers.cookie",
          "req.headers['webhook-signature']",
          "*.password",
          "*.refreshToken",
          "*.accessToken",
          "*.token",
        ],
        censor: "[oculto]",
      },
    },
    trustProxy: TRUSTED_PROXIES,
    bodyLimit: 64 * 1024,
  });

  const c: Container = buildContainer(env, db, app.log, overrides);

  await app.register(cors, {
    origin: env.CORS_ORIGINS ? env.CORS_ORIGINS.split(",").map((s) => s.trim()) : env.NODE_ENV !== "production",
    methods: ["GET", "POST", "PUT", "DELETE"],
    allowedHeaders: ["Authorization", "Content-Type", "Idempotency-Key"],
  });
  // Cada QR abierto consulta 30 veces por minuto, y varias personas en el mismo Wi-Fi comparten IP.
  await app.register(rateLimit, { max: 1200, timeWindow: "1 minute" });

  app.setErrorHandler((err: FastifyError | AppError | ZodError, req, reply) => {
    if (err instanceof AppError) {
      return reply.code(err.statusCode).send({ error: { code: err.code, message: err.message, details: err.details } });
    }
    if (err instanceof ZodError) {
      const first = err.issues[0];
      return reply.code(400).send({
        error: {
          code: "VALIDATION_ERROR",
          message: first?.message ?? "Datos inválidos",
          details: err.issues.map((i) => ({ path: i.path.join("."), message: i.message })),
        },
      });
    }
    const status = (err as FastifyError).statusCode;
    if (status && status < 500) {
      const code = status === 429 ? "RATE_LIMITED" : (err as FastifyError).code ?? "BAD_REQUEST";
      const message = status === 429 ? "Demasiadas solicitudes, espera un momento" : err.message;
      return reply.code(status).send({ error: { code, message } });
    }
    req.log.error({ err }, "Error no controlado");
    return reply.code(500).send({ error: { code: "INTERNAL_ERROR", message: "Ocurrió un error. Intenta de nuevo." } });
  });

  app.setNotFoundHandler((_req, reply) =>
    reply.code(404).send({ error: { code: "NOT_FOUND", message: "Ruta no encontrada" } }),
  );

  app.get("/health", async () => ({ ok: true }));
  app.get("/v1/config", async () => ({
    paymentsMode: env.PAYMENTS_MODE,
    // La app muestra la franja "SIMULACIÓN" mientras esto sea true.
    isSimulation: env.PAYMENTS_MODE === "simulation",
    paymentProvider: env.PAYMENTS_MODE === "pey" ? "Pey (CoDi)" : "Simulación",
    chargeExpirationSeconds: env.CHARGE_EXPIRATION_SECONDS,
  }));

  await authRoutes(app, c);
  await chargesRoutes(app, c);
  await insightsRoutes(app, c);
  await webhookRoutes(app, c);
  await webRoutes(app, overrides.webRoot);

  return { app, container: c };
}
