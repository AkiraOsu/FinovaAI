import { randomBytes } from "node:crypto";
import type { FastifyBaseLogger } from "fastify";
import type { Env } from "./config/env.js";
import type { Db } from "./db/db.js";
import { AssistantQuota } from "./modules/assistant/assistant-quota.js";
import { AssistantService } from "./modules/assistant/assistant.service.js";
import { AuditService } from "./modules/audit/audit.service.js";
import { AuthService } from "./modules/auth/auth.service.js";
import { TokenSigner } from "./modules/auth/crypto.js";
import { BusinessService } from "./modules/business/business.service.js";
import { ChargeSweeper } from "./modules/charges/charge-sweeper.js";
import { ChargesService } from "./modules/charges/charges.service.js";
import { GoalsService } from "./modules/goals/goals.service.js";
import { BusinessPulseService } from "./modules/insights/business-pulse.service.js";
import { SimulationService } from "./modules/charges/simulation.service.js";
import { PeyProvider } from "./modules/payments/pey.provider.js";
import type { PaymentProvider } from "./modules/payments/provider.js";
import { SimulatedProvider } from "./modules/payments/simulated.provider.js";
import { SmartFlowService } from "./modules/smartflow/smartflow.service.js";
import { StatsService } from "./modules/stats/stats.service.js";
import { PeyWebhookService } from "./modules/webhooks/pey-webhook.service.js";

export interface Container {
  env: Env;
  db: Db;
  signer: TokenSigner;
  auth: AuthService;
  business: BusinessService;
  provider: PaymentProvider;
  charges: ChargesService;
  /** Barrido de cobros reales. Null en simulación o si PEY_SWEEP_INTERVAL_SECONDS=0. */
  sweeper: ChargeSweeper | null;
  webhook: PeyWebhookService;
  /** Solo existe en modo SIMULACIÓN. */
  simulation: SimulationService | null;
  stats: StatsService;
  audit: AuditService;
  goals: GoalsService;
  pulse: BusinessPulseService;
  smartflow: SmartFlowService;
  assistant: AssistantService;
  /** Cuentas autorizadas para cobros reales (REAL_CHARGES_EMAILS). */
  canChargeReal: (email: string) => boolean;
}

export interface ContainerOverrides {
  provider?: PaymentProvider;
  assistantEnabled?: boolean;
  now?: () => Date;
  canChargeReal?: (email: string) => boolean;
}

export function buildContainer(env: Env, db: Db, log?: FastifyBaseLogger, o: ContainerOverrides = {}): Container {
  const isSimulation = env.PAYMENTS_MODE === "simulation";
  const provider: PaymentProvider =
    o.provider ?? (isSimulation ? new SimulatedProvider() : new PeyProvider(env.PEY_API_KEY!, env.PEY_API_BASE_URL, fetch, log));

  // En simulación el secreto se genera al arrancar: nadie fuera del proceso puede firmar pagos simulados.
  const webhookSecret = isSimulation
    ? `whsec_${randomBytes(32).toString("base64")}`
    : env.PEY_WEBHOOK_SECRET!;

  const signer = new TokenSigner(env.JWT_SECRET);
  const audit = new AuditService(db);
  const charges = new ChargesService(db, provider, env.CHARGE_EXPIRATION_SECONDS, audit, log);
  const sweeper =
    provider.isSimulated || env.PEY_SWEEP_INTERVAL_SECONDS === 0
      ? null
      : new ChargeSweeper(charges, {
          intervalMs: env.PEY_SWEEP_INTERVAL_SECONDS * 1000,
          batchSize: env.PEY_SWEEP_BATCH_SIZE,
          lookbackMs: env.PEY_SWEEP_LOOKBACK_HOURS * 3600_000,
          pauseMs: 250,
          log,
        });
  const webhook = new PeyWebhookService(db, charges, webhookSecret, provider.name, audit, log);
  const stats = new StatsService(db, o.now);
  const goals = new GoalsService(db, stats, audit);
  const pulse = new BusinessPulseService(stats, goals);
  const smartflow = new SmartFlowService(audit);
  return {
    env,
    db,
    signer,
    auth: new AuthService(db, signer),
    business: new BusinessService(db),
    provider,
    charges,
    sweeper,
    webhook,
    simulation: provider.isSimulated ? new SimulationService(charges, webhook) : null,
    stats,
    audit,
    goals,
    pulse,
    smartflow,
    canChargeReal: o.canChargeReal ?? ((email) => env.REAL_CHARGES_EMAILS.includes(email)),
    assistant: new AssistantService(stats, charges, pulse, goals, smartflow, {
      model: env.ASSISTANT_MODEL,
      effort: env.ASSISTANT_EFFORT,
      apiKey: env.ANTHROPIC_API_KEY,
      enabled: o.assistantEnabled,
      quota: new AssistantQuota(db),
      log,
    }),
  };
}
