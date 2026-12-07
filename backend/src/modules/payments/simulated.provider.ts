import { randomBytes } from "node:crypto";
import type { CreateQrInput, CreatedQr, PaymentProvider, ProviderPayment } from "./provider.js";

/**
 * Proveedor de SIMULACIÓN. No mueve dinero ni contacta a Banxico.
 * El `qrString` empieza con "FINOVA-SIMULACION" para que nunca se confunda con un CoDi real.
 * Los pagos simulados llegan por el mismo webhook firmado que usaría Pey (ver ChargesService.simulatePayment).
 */
export class SimulatedProvider implements PaymentProvider {
  readonly name = "simulated" as const;
  readonly isSimulated = true;

  async createQr(input: CreateQrInput): Promise<CreatedQr> {
    const providerQrId = `SIM${randomBytes(6).toString("hex").toUpperCase()}`;
    return {
      providerQrId,
      qrString: `FINOVA-SIMULACION|NO-ES-UN-COBRO-REAL|${providerQrId}|${input.amountCents}`,
    };
  }

  async listPaidPayments(): Promise<ProviderPayment[]> {
    // En simulación la única fuente de pagos es el webhook simulado.
    return [];
  }
}
