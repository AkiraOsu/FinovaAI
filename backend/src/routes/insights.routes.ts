import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { Container } from "../container.js";
import { requireBusiness } from "../http/guards.js";

export async function insightsRoutes(app: FastifyInstance, c: Container) {
  app.get("/v1/stats/overview", async (req) => {
    const businessId = await requireBusiness(c, req);
    return c.stats.overview(businessId);
  });

  app.get("/v1/stats/report", async (req) => {
    const businessId = await requireBusiness(c, req);
    const { range } = z.object({ range: z.enum(["7d", "30d", "12m"]).default("7d") }).parse(req.query);
    return c.stats.report(businessId, range);
  });

  app.post("/v1/assistant/messages", { config: { rateLimit: { max: 20, timeWindow: "1 minute" } } }, async (req) => {
    const businessId = await requireBusiness(c, req);
    const body = z
      .object({
        question: z.string().trim().min(1, "Escribe una pregunta").max(500),
        history: z
          .array(z.object({ role: z.enum(["user", "assistant"]), content: z.string().max(2000) }))
          .max(20)
          .default([]),
      })
      .parse(req.body);
    return c.assistant.ask(businessId, body.history, body.question);
  });
}
