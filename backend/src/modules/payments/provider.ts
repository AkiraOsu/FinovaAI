/**
 * Capa de integración desacoplada: el resto del backend solo conoce esta interfaz.
 * Implementaciones: `PeyProvider` (CoDi real vía https://api.pey.mx) y `SimulatedProvider` (modo SIMULACIÓN).
 */
export interface CreateQrInput {
  chargeId: string;
  amountCents: number;
  /** Máximo 40 caracteres (límite de Pey). */
  concept: string;
  /** 1 a 7 dígitos (límite de Pey). */
  numRef: string;
  /** 0 = sin vencimiento; si no, mínimo 360 s (límite de Pey). */
  expirationSeconds: number;
}

export interface CreatedQr {
  /** Identificador del QR en el proveedor (en Pey es el IDC de Banxico, campo `id`). */
  providerQrId: string;
  /** Contenido a codificar en el QR (en Pey, campo `qrString`). */
  qrString: string;
}

export interface ProviderPayment {
  providerTransactionId: string;
  amountCents: number;
  paidAt: Date;
}

export interface PaymentProvider {
  readonly name: "pey" | "simulated";
  readonly isSimulated: boolean;
  createQr(input: CreateQrInput): Promise<CreatedQr>;
  /** Pagos confirmados de un QR. Se usa para conciliar si un webhook no llegó. */
  listPaidPayments(providerQrId: string): Promise<ProviderPayment[]>;
}
