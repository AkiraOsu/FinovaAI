import type { Db } from "../../db/db.js";

/** Tope diario de preguntas que llegan a Claude. Al alcanzarlo responde el asistente por reglas, sin costo. */
export class AssistantQuota {
  constructor(
    private readonly db: Db,
    private readonly perBusiness = 40,
    private readonly global = 300,
    private readonly now: () => Date = () => new Date(),
  ) {}

  /** Aparta una pregunta. Devuelve false si el negocio o el servicio ya llegaron a su tope del día (UTC). */
  async take(businessId: string): Promise<boolean> {
    const day = this.now().toISOString().slice(0, 10);
    return this.db.tx(async (q) => {
      // Una sola pregunta a la vez pasa por aquí: así dos solicitudes simultáneas no rebasan el tope.
      await q.query("SELECT pg_advisory_xact_lock(7140211)");
      const [used] = await q.query<{ total: number; own: number }>(
        `SELECT count(*)::int AS total, count(*) FILTER (WHERE actor_id = $2)::int AS own
         FROM audit_log WHERE entity_type = 'assistant' AND entity_id = $1`,
        [day, businessId],
      );
      if (used!.total >= this.global || used!.own >= this.perBusiness) return false;
      // business_id va vacío para que estos renglones no aparezcan en la bitácora del comerciante.
      await q.query(
        `INSERT INTO audit_log (business_id, actor_type, actor_id, action, entity_type, entity_id, details)
         VALUES (NULL, 'system', $2, 'assistant.asked', 'assistant', $1, '{}')`,
        [day, businessId],
      );
      return true;
    });
  }
}
