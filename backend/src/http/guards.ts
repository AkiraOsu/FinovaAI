import type { FastifyRequest } from "fastify";
import type { Container } from "../container.js";
import { Errors } from "../lib/errors.js";

declare module "fastify" {
  interface FastifyRequest {
    userId?: string;
  }
}

/** Valida el access token (Bearer) y devuelve el id del usuario. */
export async function requireUser(c: Container, req: FastifyRequest): Promise<string> {
  const header = req.headers.authorization ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  const userId = token ? await c.signer.verifyAccess(token) : null;
  if (!userId) throw Errors.unauthorized();
  req.userId = userId;
  return userId;
}

/**
 * Devuelve el negocio del usuario autenticado. Todas las consultas de cobros, pagos y estadísticas
 * usan este id, así un usuario nunca ve datos de otro negocio aunque adivine un id.
 */
export async function requireBusiness(c: Container, req: FastifyRequest): Promise<string> {
  const userId = await requireUser(c, req);
  const business = await c.business.requireByOwner(userId);
  return business.id;
}

/** Igual que requireBusiness, y además devuelve el usuario para la bitácora de auditoría. */
export async function requireBusinessContext(c: Container, req: FastifyRequest): Promise<{ businessId: string; userId: string }> {
  const userId = await requireUser(c, req);
  const business = await c.business.requireByOwner(userId);
  return { businessId: business.id, userId };
}
