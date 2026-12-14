import { Errors } from "../../lib/errors.js";
import { toCents, toMxn } from "../../lib/money.js";
import type { CreateQrInput, CreatedQr, PaymentProvider, ProviderPayment } from "./provider.js";

/**
 * Integración con la API de Pey, basada únicamente en la documentación pública:
 *   - POST /codi/qr                     https://docs.pey.mx/en/docs/api/create-qr/
 *   - GET  /transaction/codi/qr/{id}    https://docs.pey.mx/en/docs/api/get-co-di-qr-transactions/
 *   - Esquemas y errores                https://docs.pey.mx/openapi.json
 * Autenticación: `Authorization: Bearer <api-key>`. La API key vive solo en el backend.
 */
interface PeyCreateQrResponse {
  id: string;
  qrString: string;
  qrImage?: string | null;
}

interface PeyTransaction {
  id: string;
  status: "PENDING" | "PAID";
  amount: number; // MXN
  dateCreated: number; // Unix (s)
  datePaid?: number; // Unix (s), solo si está pagada
}

interface PeyTransactionsPage {
  items: PeyTransaction[];
  nextToken: string | null;
}

interface PeyErrorBody {
  error?: { message?: string; type?: string; requestId?: string };
}

const MAX_PAGES = 5; // 20 transacciones por página → hasta 100 pagos por QR.

export class PeyProvider implements PaymentProvider {
  readonly name = "pey" as const;
  readonly isSimulated = false;

  constructor(
    private readonly apiKey: string,
    private readonly baseUrl: string,
    private readonly fetchImpl: typeof fetch = fetch,
    private readonly log?: { info(obj: object, msg: string): void; warn(obj: object, msg: string): void },
  ) {}

  async createQr(input: CreateQrInput): Promise<CreatedQr> {
    const body = {
      amount: toMxn(input.amountCents),
      concept: input.concept.slice(0, 40),
      expiration: input.expirationSeconds,
      numRef: input.numRef,
      // Pey devuelve los metadatos en el webhook; así podemos ligar el pago con nuestro cobro.
      metadata: { chargeId: input.chargeId },
    };
    const res = await this.request<PeyCreateQrResponse>("POST", "/codi/qr", body);
    if (!res.id || !res.qrString) throw Errors.provider("Pey no devolvió el código QR");
    return { providerQrId: res.id, qrString: res.qrString };
  }

  async listPaidPayments(providerQrId: string): Promise<ProviderPayment[]> {
    const out: ProviderPayment[] = [];
    let nextToken: string | null = null;
    for (let page = 0; page < MAX_PAGES; page++) {
      const qs: string = nextToken ? `?nextToken=${encodeURIComponent(nextToken)}` : "";
      const res: PeyTransactionsPage = await this.request<PeyTransactionsPage>(
        "GET",
        `/transaction/codi/qr/${encodeURIComponent(providerQrId)}${qs}`,
      );
      for (const t of res.items ?? []) {
        if (t.status !== "PAID") continue;
        out.push({
          providerTransactionId: t.id,
          amountCents: toCents(t.amount),
          paidAt: new Date((t.datePaid ?? t.dateCreated) * 1000),
        });
      }
      nextToken = res.nextToken;
      if (!nextToken) break;
    }
    return out;
  }

  /**
   * Comprueba la API key con un GET de solo lectura documentado: GET /transaction/api-key (primera página).
   * El contrato no documenta un código para llave inválida: 401 y 403 se tratan como rechazo, cualquier otra
   * respuesta (400, 429, 5xx, red) como "no se pudo comprobar".
   */
  async checkApiKey(): Promise<"accepted" | "rejected" | "unchecked"> {
    try {
      await this.request("GET", "/transaction/api-key");
      return "accepted";
    } catch (err) {
      const status = (err as { details?: { status?: number } }).details?.status;
      return status === 401 || status === 403 ? "rejected" : "unchecked";
    }
  }

  private async request<T>(method: "GET" | "POST", path: string, body?: unknown): Promise<T> {
    let res: Response;
    try {
      res = await this.fetchImpl(`${this.baseUrl}${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${this.apiKey}`,
          Accept: "application/json",
          ...(body ? { "Content-Type": "application/json" } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
        signal: AbortSignal.timeout(15_000),
      });
    } catch (err) {
      // El detalle técnico queda en el log del servidor; al cliente solo llega el mensaje genérico.
      const e = err as { name?: string; code?: string; cause?: { code?: string } };
      this.log?.warn(
        { method, path: path.split("?")[0], errName: e.name, errCode: e.code ?? e.cause?.code },
        "No se pudo contactar a Pey",
      );
      throw Errors.provider("No se pudo contactar a Pey");
    }
    const text = await res.text();
    let json: unknown = {};
    try {
      json = text ? JSON.parse(text) : {};
    } catch {
      if (res.ok) throw Errors.provider("Pey devolvió una respuesta inválida", { status: res.status });
    }
    if (!res.ok) {
      const e = (json as PeyErrorBody).error ?? {};
      // Se guarda el requestId de Pey para soporte; nunca la API key.
      throw Errors.provider(peyMessage(e.type, res.status), { status: res.status, type: e.type, requestId: e.requestId });
    }
    return json as T;
  }
}

function peyMessage(type: string | undefined, status: number): string {
  switch (type) {
    case "INVALID_AMOUNT":
      return "Pey rechazó el monto del cobro";
    case "CALL_LIMIT_REACHED":
      return "Se alcanzó el límite de llamadas a Pey; intenta en unos minutos";
    case "SERVICE_UNAVAILABLE":
    case "FLAGS_UNAVAILABLE":
      return "CoDi no está disponible en este momento";
    case "INVALID_STATE":
      return "La cuenta CoDi no está activa en Pey";
    default:
      return `Pey respondió con un error (${status})`;
  }
}
