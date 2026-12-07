import type { Db, Queryable } from "../../db/db.js";

/**
 * Bitácora de auditoría de solo inserción. Registra quién hizo qué sobre cada cobro, pago, meta y webhook.
 * Nunca guarda tokens, firmas ni llaves: solo identificadores y montos.
 */
export type AuditActor =
  | { type: "user"; id: string }
  | { type: "provider"; id: "pey" | "simulated" }
  | { type: "system"; id?: string };

export type AuditAction =
  | "charge.created"
  | "charge.cancelled"
  | "charge.expired"
  | "payment.recorded"
  | "webhook.rejected"
  | "goal.set"
  | "goal.deleted"
  | "smartflow.proposed";

export interface AuditEntry {
  businessId: string | null;
  actor: AuditActor;
  action: AuditAction;
  entityType: "charge" | "payment" | "webhook" | "goal" | "smartflow";
  entityId?: string | null;
  details?: Record<string, unknown>;
}

export interface AuditDto {
  id: string;
  actorType: string;
  actorId: string | null;
  action: string;
  entityType: string;
  entityId: string | null;
  details: Record<string, unknown>;
  createdAt: Date;
}

interface AuditRow {
  id: string;
  actor_type: string;
  actor_id: string | null;
  action: string;
  entity_type: string;
  entity_id: string | null;
  details: Record<string, unknown> | string;
  created_at: Date;
}

export class AuditService {
  constructor(private readonly db: Db) {}

  /** `q` permite registrar dentro de la misma transacción que el cambio auditado. */
  async record(entry: AuditEntry, q: Queryable = this.db): Promise<void> {
    await q.query(
      `INSERT INTO audit_log (business_id, actor_type, actor_id, action, entity_type, entity_id, details)
       VALUES ($1, $2, $3, $4, $5, $6, $7::jsonb)`,
      [
        entry.businessId,
        entry.actor.type,
        entry.actor.id ?? null,
        entry.action,
        entry.entityType,
        entry.entityId ?? null,
        JSON.stringify(entry.details ?? {}),
      ],
    );
  }

  async list(businessId: string, opts: { limit: number; entityId?: string }): Promise<AuditDto[]> {
    const params: unknown[] = [businessId];
    let where = "business_id = $1";
    if (opts.entityId) {
      params.push(opts.entityId);
      where += ` AND entity_id = $${params.length}`;
    }
    params.push(opts.limit);
    const rows = await this.db.query<AuditRow>(
      `SELECT id, actor_type, actor_id, action, entity_type, entity_id, details, created_at
       FROM audit_log WHERE ${where} ORDER BY created_at DESC LIMIT $${params.length}`,
      params,
    );
    return rows.map((r) => ({
      id: r.id,
      actorType: r.actor_type,
      actorId: r.actor_id,
      action: r.action,
      entityType: r.entity_type,
      entityId: r.entity_id,
      details: typeof r.details === "string" ? JSON.parse(r.details) : r.details,
      createdAt: r.created_at,
    }));
  }
}
