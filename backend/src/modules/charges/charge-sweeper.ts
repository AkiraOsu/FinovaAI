import type { ChargeLogger, ChargesService } from "./charges.service.js";

export interface SweeperOptions {
  /** Tiempo entre corridas. */
  intervalMs: number;
  /** Máximo de cobros que se consultan a Pey por corrida. */
  batchSize: number;
  /** Cuánto tiempo después de cancelarse/vencer se sigue preguntando por un cobro sin pagos. */
  lookbackMs: number;
  /** Pausa entre consultas a Pey, para no llegar en ráfaga a su límite de llamadas. */
  pauseMs?: number;
  now?: () => number;
  log?: ChargeLogger;
}

export type SweepStatus = "ok" | "busy" | "backoff" | "aborted" | "stopped";
export interface SweepResult {
  status: SweepStatus;
  checked: number;
  recovered: number;
}

const MAX_CONSECUTIVE_FAILURES = 3;
const MAX_BACKOFF_MS = 30 * 60_000;
const MIN_GAP_MS = 1000;

/**
 * Barrido de cobros reales: pregunta a Pey por los cobros PENDING o cancelados hace poco, para no perder un
 * pago cuyo webhook llegó con Render dormido. Una sola corrida a la vez, acotada por lote; al primer
 * CALL_LIMIT_REACHED (429) o tras 3 fallos seguidos corta y espera con retroceso exponencial
 * (intervalo x2 por corrida fallida seguida, tope 30 min). El contrato de Pey no publica cifras de límite.
 */
export class ChargeSweeper {
  private running: Promise<SweepResult> | null = null;
  private timer: NodeJS.Timeout | null = null;
  private stopped = false;
  private failedRuns = 0;
  private retryAt = 0;
  private readonly now: () => number;

  constructor(
    private readonly charges: ChargesService,
    private readonly opts: SweeperOptions,
  ) {
    this.now = opts.now ?? Date.now;
  }

  /** Espera actual por retroceso (0 si la última corrida fue buena). */
  get backoffMs(): number {
    return this.failedRuns === 0 ? 0 : Math.min(this.opts.intervalMs * 2 ** (this.failedRuns - 1), MAX_BACKOFF_MS);
  }

  /** Programa la primera corrida de inmediato y las siguientes por intervalo. No bloquea. */
  start(): void {
    if (this.timer || this.stopped) return;
    this.schedule(0);
  }

  /** Detiene el temporizador y espera la corrida en curso (máximo `timeoutMs`). */
  async stop(o: { timeoutMs?: number } = {}): Promise<void> {
    this.stopped = true;
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
    const inFlight = this.running;
    if (!inFlight) return;
    await Promise.race([inFlight.catch(() => undefined), new Promise((r) => setTimeout(r, o.timeoutMs ?? 5000).unref())]);
  }

  runOnce(): Promise<SweepResult> {
    if (this.running) return Promise.resolve({ status: "busy", checked: 0, recovered: 0 });
    if (this.stopped) return Promise.resolve({ status: "stopped", checked: 0, recovered: 0 });
    if (this.now() < this.retryAt) return Promise.resolve({ status: "backoff", checked: 0, recovered: 0 });
    const run = this.sweep().finally(() => {
      this.running = null;
    });
    this.running = run;
    return run;
  }

  private schedule(delayMs: number) {
    if (this.stopped) return;
    this.timer = setTimeout(() => {
      this.timer = null;
      void this.runOnce()
        .catch((err) => this.opts.log?.warn({ err: err instanceof Error ? err.message : "error" }, "Falló el barrido de cobros"))
        .finally(() => this.schedule(Math.max(this.opts.intervalMs, this.backoffMs)));
    }, delayMs);
    this.timer.unref();
  }

  private async sweep(): Promise<SweepResult> {
    const result: SweepResult = { status: "ok", checked: 0, recovered: 0 };
    const candidates = await this.charges.sweepCandidates(this.opts.batchSize, this.opts.lookbackMs / 1000);
    let consecutiveFailures = 0;
    for (const charge of candidates) {
      if (this.stopped) {
        result.status = "stopped";
        return result;
      }
      const r = await this.charges.reconcileAndExpire(charge, MIN_GAP_MS);
      if (r.outcome === "skipped") continue;
      result.checked += 1;
      if (r.outcome === "verified") {
        consecutiveFailures = 0;
        result.recovered += r.recorded;
      } else {
        consecutiveFailures += 1;
        if (r.rateLimited || consecutiveFailures >= MAX_CONSECUTIVE_FAILURES) {
          result.status = "aborted";
          break;
        }
      }
      if (this.opts.pauseMs) await new Promise((res) => setTimeout(res, this.opts.pauseMs));
    }
    if (result.status === "aborted") {
      this.failedRuns += 1;
      this.retryAt = this.now() + this.backoffMs;
      this.opts.log?.warn({ checked: result.checked, waitMs: this.backoffMs }, "Barrido de cobros interrumpido; se reintenta más tarde");
    } else if (result.status === "ok") {
      this.failedRuns = 0;
      this.retryAt = 0;
    }
    if (result.recovered > 0) this.opts.log?.info({ recovered: result.recovered }, "Pagos recuperados por el barrido");
    return result;
  }
}
