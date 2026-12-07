import type { FastifyInstance } from "fastify";
import type { Container } from "../container.js";

/**
 * Webhook de Pey. Registra esta URL en portal.pey.mx: {PUBLIC_BASE_URL}/v1/webhooks/pey
 * El cuerpo se lee como texto sin parsear porque la firma se calcula sobre los bytes exactos.
 */
export async function webhookRoutes(app: FastifyInstance, c: Container) {
  if (c.env.PAYMENTS_MODE !== "pey") return; // En simulación no se exponen webhooks públicos.

  app.register(async (scope) => {
    scope.removeContentTypeParser("application/json");
    scope.addContentTypeParser("application/json", { parseAs: "string", bodyLimit: 256 * 1024 }, (_req, body, done) =>
      done(null, body),
    );
    scope.post("/v1/webhooks/pey", { config: { rateLimit: { max: 600, timeWindow: "1 minute" } } }, async (req) => {
      const result = await c.webhook.handle(String(req.body ?? ""), req.headers);
      req.log.info({ webhookId: req.headers["webhook-id"], result: result.status }, "Webhook Pey procesado");
      return { received: true };
    });
  });
}
