import { Webhook, WebhookVerificationError } from "standardwebhooks";
import type { Db } from "../../db/db.js";
import { AppError, Errors } from "../../lib/errors.js";
import { toCents } from "../../lib/money.js";
import type { AuditService } from "../audit/audit.service.js";
import type { ChargesService } from "../charges/charges.service.js";

/**
 * Webhook `codi.qr.payment_received` de Pey (https://docs.pey.mx/en/docs/webhooks/codi/qr/).
 * Firmado con Standard Webhooks: cabeceras webhook-id, webhook-timestamp y webhook-signature.
 */
export interface PeyQrPaymentEvent {
  type: "codi.qr.payment_received";
  amount: number; // MXN
  apiKeyId?: string;
  bankAccountId?: string;
  codiQrId: string;
  concept?: string;
  datePaid: number; // Unix (s)
  metadata?: Record<string, string>;
  numRef?: string;
  transactionId: string;
}

export type WebhookResult = { status: "processed" | "duplicate" | "ignored"; detail?: string };

export class PeyWebhookService {
  private readonly verifier: Webhook;

  constructor(
    private readonly db: Db,
    private readonly charges: ChargesService,
    secret: string,
    /** "pey" para el webhook real, "simulated" para el que genera el modo SIMULACIÓN. */
    private readonly providerName: "pey" | "simulated",
    private readonly audit: AuditService,
    private readonly log?: { warn(obj: object, msg: string): void },
  ) {
    this.verifier = new Webhook(secret);
  }

  /** Firma un payload como lo haría Pey. Solo se usa en modo SIMULACIÓN y en pruebas. */
  sign(eventId: string, timestamp: Date, rawBody: string): string {
    return this.verifier.sign(eventId, timestamp, rawBody);
  }

  async handle(rawBody: string, headers: Record<string, string | string[] | undefined>): Promise<WebhookResult> {
    const h = {
      "webhook-id": one(headers["webhook-id"]),
      "webhook-timestamp": one(headers["webhook-timestamp"]),
      "webhook-signature": one(headers["webhook-signature"]),
    };
    let event: PeyQrPaymentEvent;
    try {
      // Verifica firma HMAC y que el timestamp no tenga más de 5 minutos (protección contra repetición).
      event = this.verifier.verify(rawBody, h) as PeyQrPaymentEvent;
    } catch (err) {
      if (err instanceof WebhookVerificationError) {
        // Solo al log: cualquiera puede enviar POST sin firma y escribir en la base llenaría el Postgres gratuito.
        this.log?.warn(
          { provider: this.providerName, webhookId: h["webhook-id"].slice(0, 100), reason: err.message.slice(0, 200) },
          "Webhook rechazado por firma inválida",
        );
        throw new AppError(401, "INVALID_SIGNATURE", "Firma de webhook inválida");
      }
      throw err;
    }

    const eventId = h["webhook-id"];
    const inserted = await this.db.query<{ id: string }>(
      `INSERT INTO webhook_events (provider, event_id, event_type, payload) VALUES ($1, $2, $3, $4::jsonb)
       ON CONFLICT (provider, event_id) DO NOTHING RETURNING id`,
      [this.providerName, eventId, event.type ?? "unknown", rawBody],
    );
    if (!inserted.length) {
      const [prev] = await this.db.query<{ processed_at: Date | null }>(
        "SELECT processed_at FROM webhook_events WHERE provider = $1 AND event_id = $2",
        [this.providerName, eventId],
      );
      if (prev?.processed_at) return { status: "duplicate" };
    }

    try {
      const result = await this.process(event);
      await this.db.query(
        "UPDATE webhook_events SET processed_at = now(), error = NULL WHERE provider = $1 AND event_id = $2",
        [this.providerName, eventId],
      );
      return result;
    } catch (err) {
      await this.db.query("UPDATE webhook_events SET error = $3 WHERE provider = $1 AND event_id = $2", [
        this.providerName,
        eventId,
        err instanceof Error ? err.message.slice(0, 500) : "error",
      ]);
      throw err;
    }
  }

  private async process(event: PeyQrPaymentEvent): Promise<WebhookResult> {
    if (event.type !== "codi.qr.payment_received") return { status: "ignored", detail: `tipo ${event.type}` };
    if (!event.codiQrId || !event.transactionId || typeof event.amount !== "number") {
      throw Errors.badRequest("Payload de webhook incompleto");
    }
    let charge = await this.charges.findByProviderQrId(this.providerName, event.codiQrId);
    if (!charge && event.metadata?.chargeId) {
      // Respaldo por metadata: solo si el cobro aún no tiene QR registrado. Con un QR registrado distinto,
      // el evento es de otro QR y no puede pagar este cobro.
      const byMeta = await this.charges.findById(String(event.metadata.chargeId));
      if (byMeta && byMeta.provider_qr_id && byMeta.provider_qr_id !== event.codiQrId) {
        this.log?.warn(
          { chargeId: byMeta.id, eventQrId: String(event.codiQrId).slice(0, 60) },
          "Evento ignorado: su codiQrId no corresponde al cobro de su metadata",
        );
      } else {
        charge = byMeta;
      }
    }
    // QR creado fuera de FINOVA con la misma API key: se registra el evento pero no hay cobro que actualizar.
    if (!charge || charge.provider !== this.providerName) return { status: "ignored", detail: "QR desconocido" };

    const outcome = await this.db.tx((q) =>
      this.charges.recordPayment(
        q,
        charge.id,
        {
          providerTransactionId: event.transactionId,
          amountCents: toCents(event.amount),
          paidAt: new Date((event.datePaid ?? Math.floor(Date.now() / 1000)) * 1000),
        },
        this.providerName,
      ),
    );
    return { status: outcome === "recorded" ? "processed" : "duplicate" };
  }
}

const one = (v: string | string[] | undefined) => (Array.isArray(v) ? (v[0] ?? "") : (v ?? ""));
