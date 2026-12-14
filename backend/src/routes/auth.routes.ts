import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { Container } from "../container.js";
import { requireUser } from "../http/guards.js";

const Email = z.string().trim().toLowerCase().email("Correo inválido").max(254);
const Password = z
  .string()
  .min(8, "La contraseña debe tener al menos 8 caracteres")
  .max(128)
  .regex(/[A-Za-z]/, "Incluye al menos una letra")
  .regex(/[0-9]/, "Incluye al menos un número");

const authLimit = { config: { rateLimit: { max: 10, timeWindow: "1 minute" } } };

export async function authRoutes(app: FastifyInstance, c: Container) {
  app.post("/v1/auth/register", authLimit, async (req, reply) => {
    const body = z
      .object({ email: Email, password: Password, fullName: z.string().trim().min(2, "Escribe tu nombre").max(80) })
      .parse(req.body);
    reply.code(201);
    return c.auth.register(body);
  });

  app.post("/v1/auth/login", authLimit, async (req) => {
    const body = z.object({ email: Email, password: z.string().min(1).max(128) }).parse(req.body);
    return c.auth.login(body.email, body.password, req.ip);
  });

  app.post("/v1/auth/refresh", authLimit, async (req) => {
    const body = z.object({ refreshToken: z.string().min(20).max(200) }).parse(req.body);
    return c.auth.refresh(body.refreshToken);
  });

  app.post("/v1/auth/logout", async (req, reply) => {
    const body = z.object({ refreshToken: z.string().min(20).max(200) }).parse(req.body);
    await c.auth.logout(body.refreshToken);
    reply.code(204);
  });

  app.post("/v1/auth/password/forgot", authLimit, async (req) => {
    const body = z.object({ email: Email }).parse(req.body);
    const token = await c.auth.createPasswordReset(body.email);
    // Sin proveedor de correo configurado. En desarrollo se devuelve el token para probar el flujo;
    // en producción la respuesta es idéntica exista o no la cuenta.
    // La URL pública HTTPS descarta un servidor publicado al que le falte NODE_ENV=production.
    const isLocal = c.env.NODE_ENV !== "production" && !c.env.PUBLIC_BASE_URL.startsWith("https://");
    const devResetToken = isLocal && token ? token : undefined;
    return {
      message: "Si el correo está registrado, recibirás instrucciones para restablecer tu contraseña.",
      emailDelivery: "not_configured",
      devResetToken,
    };
  });

  app.post("/v1/auth/password/reset", authLimit, async (req, reply) => {
    const body = z.object({ token: z.string().min(10).max(200), password: Password }).parse(req.body);
    await c.auth.resetPassword(body.token, body.password);
    reply.code(204);
  });

  app.get("/v1/me", async (req) => {
    const userId = await requireUser(c, req);
    const [user, business] = await Promise.all([c.auth.getUser(userId), c.business.findByOwner(userId)]);
    return { user, business };
  });

  app.put("/v1/business", async (req) => {
    const userId = await requireUser(c, req);
    const body = z
      .object({
        name: z.string().trim().min(2, "Escribe el nombre del negocio").max(80),
        category: z.string().trim().max(40).nullish(),
        rfc: z
          .string()
          .trim()
          .toUpperCase()
          .regex(/^([A-ZÑ&]{3,4})\d{6}([A-Z\d]{3})$/, "RFC con formato inválido")
          .nullish()
          .or(z.literal("").transform(() => null)),
      })
      .parse(req.body);
    return c.business.upsert(userId, body);
  });
}
