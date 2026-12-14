/**
 * Cuenta intentos fallidos por llave (correo, o correo e IP) y bloquea la llave al llegar al tope de la ventana.
 * Vive en memoria porque el servicio corre en una sola instancia; un reinicio lo pone en cero.
 */
export class LoginThrottle {
  private readonly failures = new Map<string, { count: number; resetAt: number }>();

  constructor(
    private readonly max = 20,
    private readonly windowMs = 15 * 60_000,
    private readonly now: () => number = Date.now,
  ) {}

  isBlocked(key: string): boolean {
    const f = this.failures.get(key);
    return !!f && f.resetAt > this.now() && f.count >= this.max;
  }

  fail(key: string): void {
    const t = this.now();
    const f = this.failures.get(key);
    if (f && f.resetAt > t) {
      f.count += 1;
      return;
    }
    if (this.failures.size >= 10_000) {
      for (const [k, value] of this.failures) if (value.resetAt <= t) this.failures.delete(k);
      if (this.failures.size >= 10_000) this.failures.delete(this.failures.keys().next().value!);
    }
    this.failures.set(key, { count: 1, resetAt: t + this.windowMs });
  }

  clear(key: string): void {
    this.failures.delete(key);
  }
}
