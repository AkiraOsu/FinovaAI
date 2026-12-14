/** Error de dominio con un código estable que la app móvil puede traducir a un mensaje amigable. */
export class AppError extends Error {
  constructor(
    public readonly statusCode: number,
    public readonly code: string,
    message: string,
    public readonly details?: unknown,
  ) {
    super(message);
    this.name = "AppError";
  }
}

export const Errors = {
  badRequest: (message: string, details?: unknown) => new AppError(400, "BAD_REQUEST", message, details),
  unauthorized: (message = "Sesión inválida o expirada") => new AppError(401, "UNAUTHORIZED", message),
  forbidden: (message = "No tienes acceso a este recurso", code = "FORBIDDEN") => new AppError(403, code, message),
  notFound: (what = "Recurso") => new AppError(404, "NOT_FOUND", `${what} no encontrado`),
  conflict: (code: string, message: string) => new AppError(409, code, message),
  provider: (message: string, details?: unknown) => new AppError(502, "PAYMENT_PROVIDER_ERROR", message, details),
  tooMany: (message: string) => new AppError(429, "RATE_LIMITED", message),
  unavailable: (message: string) => new AppError(503, "SERVICE_UNAVAILABLE", message),
};
