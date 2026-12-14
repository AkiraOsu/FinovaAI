import type { Db } from "../../db/db.js";
import { Errors } from "../../lib/errors.js";
import {
  ACCESS_TOKEN_TTL_SECONDS,
  REFRESH_TOKEN_TTL_DAYS,
  TokenSigner,
  hashPassword,
  randomToken,
  sha256,
  verifyPassword,
} from "./crypto.js";
import { LoginThrottle } from "./login-throttle.js";

export interface UserRow {
  id: string;
  email: string;
  full_name: string;
  password_hash: string;
  created_at: Date;
}

export interface Session {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
  user: { id: string; email: string; fullName: string };
}

const RESET_TTL_MINUTES = 30;

/** Dos pestañas, o un reintento cuya respuesta se perdió, pueden presentar el mismo refresh token casi a la vez. */
const ROTATION_GRACE_SECONDS = 30;

/** Se compara contra este hash cuando el correo no existe, para que la respuesta tarde lo mismo. */
const DUMMY_HASH = hashPassword(randomToken());

export class AuthService {
  constructor(
    private readonly db: Db,
    private readonly signer: TokenSigner,
    /** Por correo e IP: quien adivina contraseñas no deja fuera al dueño, que entra desde otra red. */
    private readonly throttle = new LoginThrottle(20),
    /** Por correo, desde cualquier IP: tope alto contra ataques repartidos en muchas redes. */
    private readonly emailThrottle = new LoginThrottle(200),
  ) {}

  async register(input: { email: string; password: string; fullName: string }): Promise<Session> {
    const email = input.email.trim().toLowerCase();
    const existing = await this.db.query("SELECT 1 FROM users WHERE email = $1", [email]);
    if (existing.length) throw Errors.conflict("EMAIL_TAKEN", "Ya existe una cuenta con este correo");
    const hash = await hashPassword(input.password);
    const [user] = await this.db.query<UserRow>(
      "INSERT INTO users (email, password_hash, full_name) VALUES ($1, $2, $3) RETURNING *",
      [email, hash, input.fullName.trim()],
    );
    return this.issueSession(user!);
  }

  async login(emailRaw: string, password: string, ip = ""): Promise<Session> {
    const email = emailRaw.trim().toLowerCase();
    const [user] = await this.db.query<UserRow>("SELECT * FROM users WHERE email = $1", [email]);
    // Mismo mensaje para correo inexistente o contraseña incorrecta (no revela cuentas existentes).
    const source = `${email}|${ip}`;
    if (this.throttle.isBlocked(source) || this.emailThrottle.isBlocked(email)) {
      throw Errors.tooMany("Demasiados intentos con este correo. Espera 15 minutos e intenta de nuevo");
    }
    const matches = await verifyPassword(password, user?.password_hash ?? (await DUMMY_HASH));
    if (!user || !matches) {
      this.throttle.fail(source);
      this.emailThrottle.fail(email);
      throw Errors.unauthorized("Correo o contraseña incorrectos");
    }
    this.throttle.clear(source);
    return this.issueSession(user);
  }

  /** Rota el refresh token: el anterior queda revocado y se emite uno nuevo. */
  async refresh(refreshToken: string): Promise<Session> {
    const hash = sha256(refreshToken);
    const result = await this.db.tx(async (q): Promise<Session | "reused" | null> => {
      const [row] = await q.query<{ id: string; user_id: string; expires_at: Date; revoked_at: Date | null; just_rotated: boolean }>(
        `SELECT id, user_id, expires_at, revoked_at,
                coalesce(rotated_at > now() - make_interval(secs => $2::int), false) AS just_rotated
         FROM refresh_tokens WHERE token_hash = $1 FOR UPDATE`,
        [hash, ROTATION_GRACE_SECONDS],
      );
      if (!row) return null;
      if (row.revoked_at && !row.just_rotated) {
        // Reutilización de un token revocado: posible robo. Se revocan todas las sesiones del usuario.
        // Se devuelve un marcador (no se lanza error) para que la transacción confirme la revocación.
        await this.revokeAll(q, row.user_id);
        return "reused";
      }
      if (new Date(row.expires_at) < new Date()) return null;
      // Dentro de la gracia se conserva la primera rotación: el plazo no se extiende con cada reintento.
      await q.query("UPDATE refresh_tokens SET revoked_at = now(), rotated_at = now() WHERE id = $1 AND revoked_at IS NULL", [
        row.id,
      ]);
      const [user] = await q.query<UserRow>("SELECT * FROM users WHERE id = $1", [row.user_id]);
      if (!user) return null;
      return this.issueSession(user, q);
    });
    if (!result || result === "reused") throw Errors.unauthorized();
    return result;
  }

  async logout(refreshToken: string): Promise<void> {
    const hash = sha256(refreshToken);
    await this.db.query("UPDATE refresh_tokens SET revoked_at = now() WHERE token_hash = $1 AND revoked_at IS NULL", [hash]);
    // Tras cerrar sesión, un token recién rotado ya no sirve para abrir otra.
    await this.db.query(
      "UPDATE refresh_tokens SET rotated_at = NULL WHERE rotated_at IS NOT NULL AND user_id = (SELECT user_id FROM refresh_tokens WHERE token_hash = $1)",
      [hash],
    );
  }

  private async revokeAll(q: { query: Db["query"] }, userId: string): Promise<void> {
    await q.query(
      `UPDATE refresh_tokens SET revoked_at = coalesce(revoked_at, now()), rotated_at = NULL
       WHERE user_id = $1 AND (revoked_at IS NULL OR rotated_at IS NOT NULL)`,
      [userId],
    );
  }

  /**
   * Genera un token de recuperación. No hay proveedor de correo configurado todavía:
   * el token se devuelve al llamador, que decide si exponerlo (solo en desarrollo).
   */
  async createPasswordReset(emailRaw: string): Promise<string | null> {
    const [user] = await this.db.query<{ id: string }>("SELECT id FROM users WHERE email = $1", [
      emailRaw.trim().toLowerCase(),
    ]);
    if (!user) return null;
    const token = randomToken(24);
    await this.db.query(
      `INSERT INTO password_resets (user_id, token_hash, expires_at)
       VALUES ($1, $2, now() + make_interval(mins => $3))`,
      [user.id, sha256(token), RESET_TTL_MINUTES],
    );
    return token;
  }

  async resetPassword(token: string, newPassword: string): Promise<void> {
    await this.db.tx(async (q) => {
      const [row] = await q.query<{ id: string; user_id: string }>(
        `SELECT id, user_id FROM password_resets
         WHERE token_hash = $1 AND used_at IS NULL AND expires_at > now() FOR UPDATE`,
        [sha256(token)],
      );
      if (!row) throw Errors.badRequest("El enlace de recuperación no es válido o ya expiró");
      await q.query("UPDATE users SET password_hash = $1 WHERE id = $2", [await hashPassword(newPassword), row.user_id]);
      await q.query("UPDATE password_resets SET used_at = now() WHERE id = $1", [row.id]);
      await this.revokeAll(q, row.user_id);
    });
  }

  async getUser(userId: string) {
    const [user] = await this.db.query<UserRow>("SELECT * FROM users WHERE id = $1", [userId]);
    if (!user) throw Errors.unauthorized();
    return { id: user.id, email: user.email, fullName: user.full_name };
  }

  private async issueSession(user: UserRow, q: { query: Db["query"] } = this.db): Promise<Session> {
    const refreshToken = randomToken(32);
    await q.query(
      `INSERT INTO refresh_tokens (user_id, token_hash, expires_at)
       VALUES ($1, $2, now() + make_interval(days => $3))`,
      [user.id, sha256(refreshToken), REFRESH_TOKEN_TTL_DAYS],
    );
    return {
      accessToken: await this.signer.signAccess(user.id),
      refreshToken,
      expiresIn: ACCESS_TOKEN_TTL_SECONDS,
      user: { id: user.id, email: user.email, fullName: user.full_name },
    };
  }
}
