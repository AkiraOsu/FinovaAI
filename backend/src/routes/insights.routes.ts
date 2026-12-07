import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { Container } from "../container.js";
import { requireBusiness, requireBusinessContext } from "../http/guards.js";
import { MAX_PROPOSAL_CENTS } from "../modules/smartflow/smartflow.service.js";

const GoalPeriod = z.enum(["day", "week", "month"]);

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

  app.get("/v1/insights/pulse", async (req) => {
    const businessId = await requireBusiness(c, req);
    return c.pulse.pulse(businessId);
  });

  app.get("/v1/goals", async (req) => {
    const businessId = await requireBusiness(c, req);
    return { items: await c.goals.current(businessId) };
  });

  app.put("/v1/goals", async (req) => {
    const { businessId, userId } = await requireBusinessContext(c, req);
    const body = z
      .object({
        period: GoalPeriod,
        targetCents: z.number().int().min(100, "La meta debe ser de al menos $1.00").max(100 * MAX_PROPOSAL_CENTS, "Meta demasiado alta"),
      })
      .strict()
      .parse(req.body);
    return c.goals.set(businessId, userId, body.period, body.targetCents);
  });

  app.delete<{ Params: { period: string } }>("/v1/goals/:period", async (req, reply) => {
    const { businessId, userId } = await requireBusinessContext(c, req);
    await c.goals.remove(businessId, userId, GoalPeriod.parse(req.params.period));
    return reply.code(204).send();
  });

  // SmartFlow: interpreta la instrucción y devuelve una propuesta. No crea cobros.
  app.post("/v1/smartflow/interpret", { config: { rateLimit: { max: 60, timeWindow: "1 minute" } } }, async (req) => {
    const businessId = await requireBusiness(c, req);
    const { text } = z.object({ text: z.string().trim().min(1, "Escribe una instrucción").max(300) }).parse(req.body);
    return c.smartflow.interpret(businessId, text);
  });

  app.get("/v1/audit", async (req) => {
    const businessId = await requireBusiness(c, req);
    const { limit } = z.object({ limit: z.coerce.number().int().min(1).max(100).default(30) }).parse(req.query);
    return { items: await c.audit.list(businessId, { limit }) };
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
