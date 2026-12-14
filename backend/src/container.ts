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
  charges: ChargesService;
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
    o.provider ?? (isSimulation ? new SimulatedProvider() : new PeyProvider(env.PEY_API_KEY!, env.PEY_API_BASE_URL));

  // En simulación el secreto se genera al arrancar: nadie fuera del proceso puede firmar pagos simulados.
  const webhookSecret = isSimulation
    ? `whsec_${randomBytes(32).toString("base64")}`
    : env.PEY_WEBHOOK_SECRET!;

  const signer = new TokenSigner(env.JWT_SECRET);
  const audit = new AuditService(db);
  const charges = new ChargesService(db, provider, env.CHARGE_EXPIRATION_SECONDS, audit);
  const webhook = new PeyWebhookService(db, charges, webhookSecret, provider.name, audit);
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
    charges,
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
