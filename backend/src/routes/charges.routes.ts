import type { FastifyInstance } from "fastify";
import { z } from "zod";
import type { Container } from "../container.js";
import { requireBusiness, requireBusinessContext } from "../http/guards.js";
import { Errors } from "../lib/errors.js";

const MAX_CHARGE_CENTS = 10_000_000; // $100,000 MXN por cobro (límite de la app, ajustable).

export async function chargesRoutes(app: FastifyInstance, c: Container) {
  app.post("/v1/charges", { config: { rateLimit: { max: 30, timeWindow: "1 minute" } } }, async (req, reply) => {
    const { businessId, userId } = await requireBusinessContext(c, req);
    // Todos los cobros reales llegan a la cuenta de la API key de Pey. Solo cobra quien es dueño de esa cuenta
    // o tiene su permiso; si cualquiera pudiera registrarse y cobrar, el dinero de sus clientes llegaría a otro.
    if (c.env.PAYMENTS_MODE === "pey") {
      const { email } = await c.auth.getUser(userId);
      if (!c.canChargeReal(email)) {
        throw Errors.forbidden("Tu negocio todavía no está habilitado para cobros reales en FINOVA", "REAL_CHARGES_NOT_ENABLED");
      }
    }
    // `.strict()` rechaza campos extra: la app no puede mandar status, paidAt ni nada que marque el cobro como pagado.
    const body = z
      .object({
        amountCents: z.number().int().min(1, "El monto debe ser mayor a cero").max(MAX_CHARGE_CENTS, "Monto demasiado alto"),
        concept: z.string().trim().max(40, "Máximo 40 caracteres").default(""),
        source: z.enum(["manual", "smartflow"]).default("manual"),
        proposalId: z.string().uuid().optional(),
      })
      .strict()
      .parse(req.body);
    const key = req.headers["idempotency-key"];
    const idempotencyKey = typeof key === "string" && /^[A-Za-z0-9_-]{8,80}$/.test(key) ? key : undefined;
    const { charge, replayed } = await c.charges.create(businessId, { ...body, idempotencyKey, userId });
    reply.code(replayed ? 200 : 201).header("Idempotent-Replayed", String(replayed));
    return charge;
  });

  app.get("/v1/charges", async (req) => {
    const businessId = await requireBusiness(c, req);
    const q = z
      .object({
        status: z.enum(["PENDING", "SUCCEEDED", "FAILED", "CANCELLED"]).optional(),
        from: z.coerce.date().optional(),
        to: z.coerce.date().optional(),
        before: z.coerce.date().optional(),
        search: z.string().trim().max(60).optional(),
        limit: z.coerce.number().int().min(1).max(100).default(30),
      })
      .parse(req.query);
    const items = await c.charges.list(businessId, q);
    return { items, nextBefore: items.length === q.limit ? items.at(-1)!.createdAt : null };
  });

  app.get("/v1/charges/concepts", async (req) => {
    const businessId = await requireBusiness(c, req);
    return { items: await c.charges.recentConcepts(businessId) };
  });

  app.get<{ Params: { id: string } }>("/v1/charges/:id", async (req) => {
    const businessId = await requireBusiness(c, req);
    return c.charges.get(businessId, req.params.id);
  });

  app.post<{ Params: { id: string } }>("/v1/charges/:id/cancel", async (req) => {
    const { businessId, userId } = await requireBusinessContext(c, req);
    return c.charges.cancel(businessId, req.params.id, userId);
  });

  app.get<{ Params: { id: string } }>("/v1/charges/:id/audit", async (req) => {
    const businessId = await requireBusiness(c, req);
    await c.charges.get(businessId, req.params.id); // 404 si el cobro no es de este negocio
    return { items: await c.audit.list(businessId, { limit: 50, entityId: req.params.id }) };
  });

  // Solo modo SIMULACIÓN: emula el pago del cliente mediante un webhook firmado.
  app.post<{ Params: { id: string } }>("/v1/charges/:id/simulate-payment", async (req) => {
    const businessId = await requireBusiness(c, req);
    if (!c.simulation) throw Errors.forbidden("La simulación de pagos está desactivada en modo real");
    return c.simulation.simulatePayment(businessId, req.params.id);
  });
}
