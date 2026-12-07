import { randomBytes } from "node:crypto";
import { Errors } from "../../lib/errors.js";
import { toMxn } from "../../lib/money.js";
import type { PeyQrPaymentEvent, PeyWebhookService } from "../webhooks/pey-webhook.service.js";
import type { ChargesService } from "./charges.service.js";

/**
 * Modo SIMULACIÓN: emula que el cliente pagó el QR. Construye un evento con la misma forma que
 * `codi.qr.payment_received` de Pey, lo firma y lo procesa con el mismo código del webhook real.
 * Así el flujo completo (QR → pago → confirmación → registro) se prueba sin dinero real.
 */
export class SimulationService {
  constructor(
    private readonly charges: ChargesService,
    private readonly webhook: PeyWebhookService,
  ) {}

  async simulatePayment(businessId: string, chargeId: string) {
    const charge = await this.charges.get(businessId, chargeId);
    if (!charge.isSimulated) throw Errors.forbidden("Solo los cobros simulados aceptan pagos simulados");
    if (charge.status !== "PENDING") throw Errors.conflict("CHARGE_NOT_PENDING", "Este cobro ya no está pendiente");

    const event: PeyQrPaymentEvent = {
      type: "codi.qr.payment_received",
      amount: toMxn(charge.amountCents),
      codiQrId: charge.providerQrId!,
      concept: charge.concept,
      datePaid: Math.floor(Date.now() / 1000),
      metadata: { chargeId: charge.id },
      numRef: charge.reference,
      transactionId: `SIMTX${randomBytes(8).toString("hex").toUpperCase()}`,
    };
    const raw = JSON.stringify(event);
    const id = `msg_sim_${randomBytes(8).toString("hex")}`;
    const now = new Date();
    await this.webhook.handle(raw, {
      "webhook-id": id,
      "webhook-timestamp": String(Math.floor(now.getTime() / 1000)),
      "webhook-signature": this.webhook.sign(id, now, raw),
    });
    return this.charges.get(businessId, chargeId);
  }
}
