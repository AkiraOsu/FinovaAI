import { randomBytes } from "node:crypto";
import type { FastifyBaseLogger } from "fastify";
import type { Env } from "./config/env.js";
import type { Db } from "./db/db.js";
import { AssistantService } from "./modules/assistant/assistant.service.js";
import { AuthService } from "./modules/auth/auth.service.js";
import { TokenSigner } from "./modules/auth/crypto.js";
import { BusinessService } from "./modules/business/business.service.js";
import { ChargesService } from "./modules/charges/charges.service.js";
import { SimulationService } from "./modules/charges/simulation.service.js";
import { PeyProvider } from "./modules/payments/pey.provider.js";
import type { PaymentProvider } from "./modules/payments/provider.js";
import { SimulatedProvider } from "./modules/payments/simulated.provider.js";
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
  assistant: AssistantService;
}

export interface ContainerOverrides {
  provider?: PaymentProvider;
  assistantEnabled?: boolean;
  now?: () => Date;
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
  const charges = new ChargesService(db, provider, env.CHARGE_EXPIRATION_SECONDS);
  const webhook = new PeyWebhookService(db, charges, webhookSecret, provider.name);
  const stats = new StatsService(db, o.now);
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
    assistant: new AssistantService(stats, charges, {
      model: env.ASSISTANT_MODEL,
      effort: env.ASSISTANT_EFFORT,
      apiKey: env.ANTHROPIC_API_KEY,
      enabled: o.assistantEnabled,
      log,
    }),
  };
}
