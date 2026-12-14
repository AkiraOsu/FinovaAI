/**
 * Freno por cuenta: aunque alguien cambie de IP, una cuenta acepta pocos intentos fallidos por ventana.
 * Vive en memoria porque el servicio corre en una sola instancia; un reinicio lo pone en cero.
 */
export class LoginThrottle {
  private readonly failures = new Map<string, { count: number; resetAt: number }>();

  constructor(
    private readonly max = 20,
    private readonly windowMs = 15 * 60_000,
    private readonly now: () => number = Date.now,
  ) {}

  isBlocked(email: string): boolean {
    const f = this.failures.get(email);
    return !!f && f.resetAt > this.now() && f.count >= this.max;
  }

  fail(email: string): void {
    const t = this.now();
    const f = this.failures.get(email);
    if (f && f.resetAt > t) {
      f.count += 1;
      return;
    }
    if (this.failures.size >= 10_000) {
      for (const [key, value] of this.failures) if (value.resetAt <= t) this.failures.delete(key);
      if (this.failures.size >= 10_000) this.failures.delete(this.failures.keys().next().value!);
    }
    this.failures.set(email, { count: 1, resetAt: t + this.windowMs });
  }

  clear(email: string): void {
    this.failures.delete(email);
  }
}
