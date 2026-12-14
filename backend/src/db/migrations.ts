import type { Db } from "./db.js";

/**
 * Migraciones en orden. Cada una se aplica una sola vez y queda registrada en `schema_migrations`.
 * El SQL es PostgreSQL estándar: funciona igual en PGlite (desarrollo) y en Supabase/PostgreSQL (producción).
 */
export const MIGRATIONS: { id: string; sql: string }[] = [
  {
    id: "001_init",
    sql: `
CREATE TABLE users (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email         text NOT NULL UNIQUE,
  password_hash text NOT NULL,
  full_name     text NOT NULL,
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE businesses (
  id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id            uuid NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  name                text NOT NULL,
  category            text,
  rfc                 text,
  verification_status text NOT NULL DEFAULT 'unverified'
                      CHECK (verification_status IN ('unverified', 'pending', 'verified')),
  created_at          timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE refresh_tokens (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash  text NOT NULL UNIQUE,
  expires_at  timestamptz NOT NULL,
  revoked_at  timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE password_resets (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash  text NOT NULL UNIQUE,
  expires_at  timestamptz NOT NULL,
  used_at     timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);

-- Un cobro = una solicitud de pago CoDi (un QR). Es la "operación" que ve el comerciante.
CREATE TABLE charges (
  id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id        uuid NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  amount_cents       integer NOT NULL CHECK (amount_cents > 0),
  concept            text NOT NULL DEFAULT '' CHECK (char_length(concept) <= 40),
  status             text NOT NULL DEFAULT 'PENDING'
                     CHECK (status IN ('PENDING', 'SUCCEEDED', 'FAILED', 'CANCELLED')),
  status_reason      text,
  provider           text NOT NULL CHECK (provider IN ('pey', 'simulated')),
  is_simulated       boolean NOT NULL,
  provider_qr_id     text,
  qr_string          text NOT NULL,
  num_ref            text NOT NULL,
  idempotency_key    text,
  expires_at         timestamptz,
  paid_at            timestamptz,
  last_reconciled_at timestamptz,
  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),
  UNIQUE (business_id, idempotency_key),
  UNIQUE (provider, provider_qr_id)
);
CREATE INDEX charges_business_created_idx ON charges (business_id, created_at DESC);

-- Un pago = dinero recibido para un cobro (confirmado por el proveedor). Un QR de Pey puede pagarse más de una vez.
CREATE TABLE payments (
  id                      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id             uuid NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  charge_id               uuid NOT NULL REFERENCES charges(id) ON DELETE CASCADE,
  provider                text NOT NULL,
  provider_transaction_id text NOT NULL,
  amount_cents            integer NOT NULL,
  is_simulated            boolean NOT NULL,
  flags                   text[] NOT NULL DEFAULT '{}',
  paid_at                 timestamptz NOT NULL,
  created_at              timestamptz NOT NULL DEFAULT now(),
  UNIQUE (provider, provider_transaction_id)
);
CREATE INDEX payments_business_paid_idx ON payments (business_id, paid_at DESC);

-- Registro de webhooks recibidos (auditoría + deduplicación por webhook-id).
CREATE TABLE webhook_events (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider     text NOT NULL,
  event_id     text NOT NULL,
  event_type   text NOT NULL,
  payload      jsonb NOT NULL,
  received_at  timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  error        text,
  UNIQUE (provider, event_id)
);
`,
  },
  {
    id: "002_audit_goals_smartflow",
    sql: `
-- Origen del cobro: el comerciante lo capturó (manual) o confirmó una propuesta de SmartFlow.
ALTER TABLE charges ADD COLUMN source text NOT NULL DEFAULT 'manual' CHECK (source IN ('manual', 'smartflow'));
ALTER TABLE charges ADD COLUMN created_by uuid REFERENCES users(id) ON DELETE SET NULL;

-- Bitácora de auditoría. Solo se insertan filas; la regla impide modificarlas.
CREATE TABLE audit_log (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id uuid REFERENCES businesses(id) ON DELETE CASCADE,
  actor_type  text NOT NULL CHECK (actor_type IN ('user', 'provider', 'system')),
  actor_id    text,
  action      text NOT NULL,
  entity_type text NOT NULL,
  entity_id   text,
  details     jsonb NOT NULL DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX audit_log_business_created_idx ON audit_log (business_id, created_at DESC);
CREATE INDEX audit_log_entity_idx ON audit_log (entity_type, entity_id);
CREATE RULE audit_log_no_update AS ON UPDATE TO audit_log DO INSTEAD NOTHING;

-- Metas de ventas por periodo (día, semana lunes a domingo, mes), en fechas de la Ciudad de México.
CREATE TABLE sales_goals (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id  uuid NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  period       text NOT NULL CHECK (period IN ('day', 'week', 'month')),
  starts_on    date NOT NULL,
  ends_on      date NOT NULL,
  target_cents bigint NOT NULL CHECK (target_cents > 0),
  created_by   uuid REFERENCES users(id) ON DELETE SET NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (business_id, period, starts_on)
);
`,
  },
  {
    id: "003_charge_verification",
    sql: `
-- Momento en que empezó la última consulta a Pey que SÍ respondió. Un cobro real solo vence
-- si esta marca es posterior a su vencimiento (o si pasó el tope de gracia sin poder verificar).
ALTER TABLE charges ADD COLUMN last_verified_at timestamptz;

-- Apoya al barrido de cobros reales abiertos o cancelados hace poco.
CREATE INDEX charges_sweep_idx ON charges (status, updated_at) WHERE provider = 'pey';
`,
  },
  {
    id: "004_refresh_rotated_at",
    sql: `
-- Momento en que un refresh token se cambió por otro. Distingue un reintento inmediato de un robo.
ALTER TABLE refresh_tokens ADD COLUMN rotated_at timestamptz;
`,
  },
];

export async function migrate(db: Db): Promise<string[]> {
  await db.exec(`CREATE TABLE IF NOT EXISTS schema_migrations (
    id text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())`);
  const done = new Set((await db.query<{ id: string }>("SELECT id FROM schema_migrations")).map((r) => r.id));
  const applied: string[] = [];
  for (const m of MIGRATIONS) {
    if (done.has(m.id)) continue;
    await db.tx(async (q) => {
      for (const stmt of splitStatements(m.sql)) await q.query(stmt);
      await q.query("INSERT INTO schema_migrations (id) VALUES ($1)", [m.id]);
    });
    applied.push(m.id);
  }
  return applied;
}

/** Divide un script SQL simple (sin funciones con `;` internos) en sentencias. */
function splitStatements(sql: string): string[] {
  return sql
    .split(/;\s*(?:\n|$)/)
    .map((s) => s.replace(/^\s*--.*$/gm, "").trim())
    .filter(Boolean);
}
