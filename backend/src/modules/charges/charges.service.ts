import { randomInt, randomUUID } from "node:crypto";
import type { Db, Queryable } from "../../db/db.js";
import { Errors } from "../../lib/errors.js";
import type { AuditService } from "../audit/audit.service.js";
import type { PaymentProvider, ProviderPayment } from "../payments/provider.js";

export type ChargeStatus = "PENDING" | "SUCCEEDED" | "FAILED" | "CANCELLED";
export type ChargeSource = "manual" | "smartflow";

export interface ChargeRow {
  id: string;
  business_id: string;
  amount_cents: number;
  concept: string;
  status: ChargeStatus;
  status_reason: string | null;
  provider: "pey" | "simulated";
  is_simulated: boolean;
  provider_qr_id: string | null;
  qr_string: string;
  num_ref: string;
  idempotency_key: string | null;
  source: ChargeSource;
  created_by: string | null;
  expires_at: Date | null;
  paid_at: Date | null;
  last_reconciled_at: Date | null;
  /** Inicio de la última consulta a Pey que respondió bien. */
  last_verified_at: Date | null;
  created_at: Date;
  updated_at: Date;
}

export interface PaymentRow {
  id: string;
  charge_id: string;
  provider: string;
  provider_transaction_id: string;
  amount_cents: number;
  is_simulated: boolean;
  flags: string[];
  paid_at: Date;
  created_at: Date;
}

export interface ChargeDto {
  id: string;
  amountCents: number;
  concept: string;
  status: ChargeStatus;
  statusReason: string | null;
  provider: "pey" | "simulated";
  isSimulated: boolean;
  qrString: string;
  reference: string;
  providerQrId: string | null;
  source: ChargeSource;
  expiresAt: Date | null;
  paidAt: Date | null;
  createdAt: Date;
  payments?: PaymentDto[];
}

export interface PaymentDto {
  id: string;
  providerTransactionId: string;
  amountCents: number;
  isSimulated: boolean;
  flags: string[];
  paidAt: Date;
}

export const toChargeDto = (c: ChargeRow, payments?: PaymentRow[]): ChargeDto => ({
  id: c.id,
  amountCents: c.amount_cents,
  concept: c.concept,
  status: c.status,
  statusReason: c.status_reason,
  provider: c.provider,
  isSimulated: c.is_simulated,
  qrString: c.qr_string,
  reference: c.num_ref,
  providerQrId: c.provider_qr_id,
  source: c.source,
  expiresAt: c.expires_at,
  paidAt: c.paid_at,
  createdAt: c.created_at,
  payments: payments?.map((p) => ({
    id: p.id,
    providerTransactionId: p.provider_transaction_id,
    amountCents: p.amount_cents,
    isSimulated: p.is_simulated,
    flags: p.flags,
    paidAt: p.paid_at,
  })),
});

export interface ListChargesFilter {
  status?: ChargeStatus;
  from?: Date;
  to?: Date;
  search?: string;
  limit: number;
  before?: Date;
}

export interface CreateChargeInput {
  amountCents: number;
  concept: string;
  idempotencyKey?: string;
  userId?: string;
  /** "smartflow" cuando el comerciante confirmó una propuesta del asistente. */
  source?: ChargeSource;
  proposalId?: string;
}

export type RecordOutcome = "recorded" | "duplicate";

const RECONCILE_EVERY_MS = 5_000;

/**
 * Tope para vencer un cobro real sin haber podido preguntar a Pey después de su vencimiento.
 * 1 hora cubre un reinicio en frío de Render y una caída corta de Pey; pasado ese tiempo el
 * comerciante no puede seguir esperando un QR muerto. El cobro vence como `expired_unverified`
 * y el barrido sigue consultando: si Pey confirma un pago, el cobro pasa a SUCCEEDED igualmente.
 */
export const UNVERIFIED_EXPIRY_GRACE_SECONDS = 3600;

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

export interface ChargeLogger {
  info(obj: object, msg: string): void;
  warn(obj: object, msg: string): void;
}

export type ReconcileResult =
  | { outcome: "skipped" }
  | { outcome: "verified"; recorded: number }
  | { outcome: "failed"; rateLimited: boolean };

/** Repetir una solicitud devuelve su cobro; usar la misma llave para otro cobro es un error, no un reintento. */
function assertSameRequest(charge: ChargeDto, input: CreateChargeInput): ChargeDto {
  if (charge.amountCents !== input.amountCents || charge.concept !== input.concept.trim()) {
    throw Errors.conflict("IDEMPOTENCY_KEY_REUSED", "Esta solicitud ya generó un cobro con otros datos. Inicia un cobro nuevo");
  }
  return charge;
}

export class ChargesService {
  constructor(
    private readonly db: Db,
    private readonly provider: PaymentProvider,
    private readonly expirationSeconds: number,
    private readonly audit: AuditService,
    private readonly log?: ChargeLogger,
  ) {}

  /** Solicitudes de creación en curso por (negocio, Idempotency-Key): evita dos QR en Pey. */
  private readonly creating = new Map<string, Promise<{ charge: ChargeDto; replayed: boolean }>>();

  get providerName() {
    return this.provider.name;
  }

  /**
   * Crea el cobro y su QR CoDi. Idempotente por (negocio, Idempotency-Key):
   * si la app reintenta la misma solicitud, recibe el mismo cobro y no se genera un segundo QR.
   */
  async create(businessId: string, input: CreateChargeInput) {
    if (!input.idempotencyKey) return this.createOnce(businessId, input);
    // Misma llave en vuelo: la segunda solicitud espera a la primera y recibe su cobro, sin crear otro QR.
    const flightKey = `${businessId}:${input.idempotencyKey}`;
    const inFlight = this.creating.get(flightKey);
    if (inFlight) return { charge: assertSameRequest((await inFlight).charge, input), replayed: true };
    const p = this.createOnce(businessId, input);
    this.creating.set(flightKey, p);
    try {
      return await p;
    } finally {
      this.creating.delete(flightKey);
    }
  }

  private async createOnce(businessId: string, input: CreateChargeInput) {
    if (input.idempotencyKey) {
      const existing = await this.findByIdempotencyKey(businessId, input.idempotencyKey);
      if (existing) return { charge: assertSameRequest(toChargeDto(existing), input), replayed: true };
    }

    const chargeId = randomUUID();
    const numRef = String(randomInt(1, 10_000_000)); // 1 a 7 dígitos, como exige Pey.
    const concept = input.concept.trim();
    const qr = await this.provider.createQr({
      chargeId,
      amountCents: input.amountCents,
      concept: concept || "Cobro FINOVA",
      numRef,
      expirationSeconds: this.expirationSeconds,
    });

    const rows = await this.db.query<ChargeRow>(
      `INSERT INTO charges (id, business_id, amount_cents, concept, provider, is_simulated, provider_qr_id,
                            qr_string, num_ref, idempotency_key, expires_at, source, created_by)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10,
               CASE WHEN $11::int > 0 THEN now() + make_interval(secs => $11::int) END, $12, $13)
       ON CONFLICT (business_id, idempotency_key) DO NOTHING
       RETURNING *`,
      [
        chargeId,
        businessId,
        input.amountCents,
        concept,
        this.provider.name,
        this.provider.isSimulated,
        qr.providerQrId,
        qr.qrString,
        numRef,
        input.idempotencyKey ?? null,
        this.expirationSeconds,
        input.source ?? "manual",
        input.userId ?? null,
      ],
    );
    if (rows[0]) {
      await this.audit.record({
        businessId,
        actor: input.userId ? { type: "user", id: input.userId } : { type: "system" },
        action: "charge.created",
        entityType: "charge",
        entityId: chargeId,
        details: {
          amountCents: input.amountCents,
          concept,
          provider: this.provider.name,
          providerQrId: qr.providerQrId,
          isSimulated: this.provider.isSimulated,
          source: input.source ?? "manual",
          ...(input.proposalId ? { proposalId: input.proposalId } : {}),
        },
      });
      return { charge: toChargeDto(rows[0]), replayed: false };
    }
    // Otra solicitud con la misma llave ganó la carrera.
    const winner = await this.findByIdempotencyKey(businessId, input.idempotencyKey!);
    return { charge: assertSameRequest(toChargeDto(winner!), input), replayed: true };
  }

  /** Detalle de un cobro. Si sigue pendiente, concilia con el proveedor y aplica el vencimiento. */
  async get(businessId: string, chargeId: string): Promise<ChargeDto> {
    let charge = await this.load(businessId, chargeId);
    if (charge.status === "PENDING") {
      await this.reconcile(charge);
      charge = await this.load(businessId, chargeId);
      if (await this.expireIfDue(charge)) charge = await this.load(businessId, chargeId);
    }
    const payments = await this.db.query<PaymentRow>(
      "SELECT * FROM payments WHERE charge_id = $1 ORDER BY paid_at ASC",
      [charge.id],
    );
    return toChargeDto(charge, payments);
  }

  /**
   * Cancela el cobro en FINOVA. Pey no documenta un endpoint para anular un QR:
   * si el cliente paga antes de que el QR expire, el pago se registra igualmente (marca `paid_after_cancel`).
   */
  async cancel(businessId: string, chargeId: string, userId?: string): Promise<ChargeDto> {
    const charge = await this.load(businessId, chargeId);
    if (charge.status !== "PENDING") throw Errors.conflict("CHARGE_NOT_PENDING", "Este cobro ya no está pendiente");
    const updated = await this.db.query<{ id: string }>(
      `UPDATE charges SET status = 'CANCELLED', status_reason = 'cancelled_by_user', updated_at = now()
       WHERE id = $1 AND status = 'PENDING' RETURNING id`,
      [chargeId],
    );
    if (updated.length) {
      await this.audit.record({
        businessId,
        actor: userId ? { type: "user", id: userId } : { type: "system" },
        action: "charge.cancelled",
        entityType: "charge",
        entityId: chargeId,
        details: { amountCents: charge.amount_cents },
      });
    }
    return this.get(businessId, chargeId);
  }

  /** Conceptos que el negocio usó en los últimos 60 días, del más frecuente al menos frecuente. */
  async recentConcepts(businessId: string, limit = 8): Promise<string[]> {
    const rows = await this.db.query<{ concept: string }>(
      `SELECT min(concept) AS concept
       FROM charges
       WHERE business_id = $1 AND concept <> '' AND created_at >= now() - interval '60 days'
       GROUP BY lower(concept)
       ORDER BY count(*) DESC, max(created_at) DESC
       LIMIT $2`,
      [businessId, limit],
    );
    return rows.map((r) => r.concept);
  }

  async list(businessId: string, f: ListChargesFilter): Promise<ChargeDto[]> {
    const where = ["business_id = $1"];
    const params: unknown[] = [businessId];
    const add = (sql: string, value: unknown) => {
      params.push(value);
      where.push(sql.replace("?", `$${params.length}`));
    };
    if (f.status) add("status = ?", f.status);
    if (f.from) add("created_at >= ?", f.from);
    if (f.to) add("created_at < ?", f.to);
    if (f.before) add("created_at < ?", f.before);
    if (f.search) {
      const term = f.search.trim();
      const digits = term.replace(/[^0-9]/g, "");
      params.push(`%${term.toLowerCase()}%`);
      const likeIdx = params.length;
      const ors = [`lower(concept) LIKE $${likeIdx}`, `num_ref = $${likeIdx + 1}`, `id::text LIKE $${likeIdx + 2}`];
      params.push(digits || "__", `${term.toLowerCase()}%`);
      if (/^\d+([.,]\d{1,2})?$/.test(term)) {
        const cents = Math.round(Number(term.replace(",", ".")) * 100);
        // amount_cents es integer de 32 bits: un número mayor no puede coincidir y desbordaría la consulta.
        if (Number.isSafeInteger(cents) && cents <= 2_147_483_647) {
          params.push(cents);
          ors.push(`amount_cents = $${params.length}`);
        }
      }
      where.push(`(${ors.join(" OR ")})`);
    }
    params.push(f.limit);
    const rows = await this.db.query<ChargeRow>(
      `SELECT * FROM charges WHERE ${where.join(" AND ")} ORDER BY created_at DESC LIMIT $${params.length}`,
      params,
    );
    return rows.map((r) => toChargeDto(r));
  }

  /**
   * Registra un pago confirmado por el proveedor. Es idempotente: la restricción única
   * (provider, provider_transaction_id) impide registrar dos veces la misma transacción
   * aunque el webhook llegue repetido o coincida con la conciliación.
   */
  async recordPayment(
    q: Queryable,
    chargeId: string,
    payment: ProviderPayment,
    provider: string,
  ): Promise<RecordOutcome> {
    const [charge] = await q.query<ChargeRow>("SELECT * FROM charges WHERE id = $1 FOR UPDATE", [chargeId]);
    if (!charge) throw Errors.notFound("Cobro");

    const flags: string[] = [];
    if (payment.amountCents !== charge.amount_cents) flags.push("amount_mismatch");
    if (charge.status === "CANCELLED") flags.push("paid_after_cancel");
    if (charge.status === "SUCCEEDED") flags.push("extra_payment");

    const inserted = await q.query<{ id: string }>(
      `INSERT INTO payments (business_id, charge_id, provider, provider_transaction_id, amount_cents,
                             is_simulated, flags, paid_at)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
       ON CONFLICT (provider, provider_transaction_id) DO NOTHING RETURNING id`,
      [
        charge.business_id,
        charge.id,
        provider,
        payment.providerTransactionId,
        payment.amountCents,
        charge.is_simulated,
        flags,
        payment.paidAt,
      ],
    );
    if (!inserted.length) return "duplicate";

    await this.audit.record(
      {
        businessId: charge.business_id,
        actor: { type: "provider", id: provider === "pey" ? "pey" : "simulated" },
        action: "payment.recorded",
        entityType: "charge",
        entityId: charge.id,
        details: {
          paymentId: inserted[0]!.id,
          providerTransactionId: payment.providerTransactionId,
          amountCents: payment.amountCents,
          flags,
          previousStatus: charge.status,
        },
      },
      q,
    );

    if (charge.status !== "SUCCEEDED") {
      // Se suman todos los pagos del cobro (incluido este): dos pagos parciales pueden completarlo.
      const [totals] = await q.query<{ total: number }>(
        "SELECT COALESCE(sum(amount_cents), 0)::int AS total FROM payments WHERE charge_id = $1",
        [charge.id],
      );
      const total = totals?.total ?? 0;
      const paidEnough = total >= charge.amount_cents;
      const successReason =
        total !== charge.amount_cents ? "amount_mismatch" : (flags.find((f) => f !== "amount_mismatch") ?? null);
      await q.query(
        `UPDATE charges SET status = $2, status_reason = $3, paid_at = $4, updated_at = now() WHERE id = $1`,
        [
          charge.id,
          paidEnough ? "SUCCEEDED" : charge.status,
          paidEnough ? successReason : "partial_payment",
          paidEnough ? payment.paidAt : charge.paid_at,
        ],
      );
    }
    return "recorded";
  }

  async findByProviderQrId(provider: string, providerQrId: string): Promise<ChargeRow | null> {
    const [row] = await this.db.query<ChargeRow>(
      "SELECT * FROM charges WHERE provider = $1 AND provider_qr_id = $2",
      [provider, providerQrId],
    );
    return row ?? null;
  }

  async findById(chargeId: string): Promise<ChargeRow | null> {
    if (!UUID.test(chargeId)) return null;
    const [row] = await this.db.query<ChargeRow>("SELECT * FROM charges WHERE id = $1", [chargeId]);
    return row ?? null;
  }

  /**
   * Plan B si el webhook no llegó: consulta a Pey los pagos del QR y los registra.
   * Reclama el turno en la base (UPDATE condicional) para que la app y el barrido no consulten a la vez
   * el mismo cobro. Si la consulta falla devuelve `failed`: quien llama no debe dar el cobro por vencido.
   */
  async reconcile(charge: ChargeRow, minGapMs = RECONCILE_EVERY_MS): Promise<ReconcileResult> {
    if (!charge.provider_qr_id || this.provider.name !== charge.provider || this.provider.isSimulated) {
      return { outcome: "skipped" };
    }
    const [claimed] = await this.db.query<{ started: Date }>(
      `UPDATE charges SET last_reconciled_at = now()
       WHERE id = $1 AND (last_reconciled_at IS NULL OR last_reconciled_at < now() - make_interval(secs => $2::float8))
       RETURNING last_reconciled_at AS started`,
      [charge.id, minGapMs / 1000],
    );
    if (!claimed) return { outcome: "skipped" };
    let payments: ProviderPayment[];
    try {
      payments = await this.provider.listPaidPayments(charge.provider_qr_id);
    } catch (err) {
      const d = (err as { details?: { status?: number; type?: string; requestId?: string } }).details ?? {};
      // Solo identificadores y códigos de Pey: nunca cabeceras, cuerpo ni la API key.
      this.log?.warn(
        { chargeId: charge.id, peyStatus: d.status, peyType: d.type, peyRequestId: d.requestId },
        "No se pudo consultar a Pey; el cobro no se da por vencido",
      );
      return { outcome: "failed", rateLimited: d.status === 429 || d.type === "CALL_LIMIT_REACHED" };
    }
    let recorded = 0;
    for (const p of payments) {
      const r = await this.db.tx((q) => this.recordPayment(q, charge.id, p, charge.provider));
      if (r === "recorded") recorded += 1;
    }
    await this.db.query("UPDATE charges SET last_verified_at = $2 WHERE id = $1", [charge.id, claimed.started]);
    return { outcome: "verified", recorded };
  }

  /**
   * Vence un cobro PENDING cuyo plazo pasó. Un cobro real solo vence si Pey respondió a una consulta
   * iniciada después del vencimiento, o si pasó el tope de gracia sin poder preguntar.
   */
  async expireIfDue(charge: ChargeRow): Promise<boolean> {
    if (charge.status !== "PENDING" || !charge.expires_at) return false;
    const rows = await this.db.query<{ id: string; status_reason: string }>(
      `UPDATE charges SET status = 'CANCELLED', updated_at = now(),
         status_reason = CASE WHEN status_reason = 'partial_payment' THEN status_reason
                              WHEN is_simulated OR provider <> 'pey' OR last_verified_at >= expires_at
                              THEN 'expired' ELSE 'expired_unverified' END
       WHERE id = $1 AND status = 'PENDING' AND expires_at < now()
         AND (is_simulated OR provider <> 'pey' OR last_verified_at >= expires_at
              OR expires_at < now() - make_interval(secs => $2::float8))
       RETURNING id, status_reason`,
      [charge.id, UNVERIFIED_EXPIRY_GRACE_SECONDS],
    );
    if (!rows.length) return false;
    const reason = rows[0]!.status_reason;
    if (reason === "expired_unverified") {
      this.log?.warn({ chargeId: charge.id }, "Cobro vencido sin poder verificar con Pey; el barrido sigue consultando");
    }
    await this.audit.record({
      businessId: charge.business_id,
      actor: { type: "system", id: "expiration" },
      action: "charge.expired",
      entityType: "charge",
      entityId: charge.id,
      details: { expiresAt: charge.expires_at, reason },
    });
    return true;
  }

  /** Consulta a Pey y aplica el vencimiento. Lo usa el barrido. */
  async reconcileAndExpire(charge: ChargeRow, minGapMs: number): Promise<ReconcileResult> {
    const result = await this.reconcile(charge, minGapMs);
    const fresh = await this.findById(charge.id);
    if (fresh) await this.expireIfDue(fresh);
    return result;
  }

  /**
   * Cobros reales que el barrido debe preguntar a Pey: abiertos (PENDING) o cancelados/vencidos hace menos
   * de `lookbackSeconds` sin el monto completo. Los pendientes van primero. Cada cobro espera entre consultas la cuarta parte de su edad,
   * entre 60 s y 1 h, y los menos consultados van primero (rotación).
   */
  async sweepCandidates(limit: number, lookbackSeconds: number): Promise<ChargeRow[]> {
    return this.db.query<ChargeRow>(
      `SELECT c.* FROM charges c
       WHERE c.provider = 'pey' AND NOT c.is_simulated AND c.provider_qr_id IS NOT NULL
         AND (c.status = 'PENDING'
              OR (c.status = 'CANCELLED' AND c.updated_at >= now() - make_interval(secs => $2::float8)
                  AND (SELECT coalesce(sum(p.amount_cents), 0) FROM payments p WHERE p.charge_id = c.id) < c.amount_cents))
         AND (c.last_reconciled_at IS NULL OR c.last_reconciled_at <=
              now() - make_interval(secs => LEAST(GREATEST(extract(epoch FROM now() - c.created_at) / 4, 60), 3600)))
       ORDER BY (c.status = 'PENDING') DESC, c.last_reconciled_at ASC NULLS FIRST, c.created_at ASC
       LIMIT $1`,
      [limit, lookbackSeconds],
    );
  }

  private async load(businessId: string, chargeId: string): Promise<ChargeRow> {
    if (!UUID.test(chargeId)) throw Errors.notFound("Cobro");
    const [row] = await this.db.query<ChargeRow>("SELECT * FROM charges WHERE id = $1 AND business_id = $2", [
      chargeId,
      businessId,
    ]);
    if (!row) throw Errors.notFound("Cobro");
    return row;
  }

  private async findByIdempotencyKey(businessId: string, key: string) {
    const [row] = await this.db.query<ChargeRow>(
      "SELECT * FROM charges WHERE business_id = $1 AND idempotency_key = $2",
      [businessId, key],
    );
    return row ?? null;
  }
}
