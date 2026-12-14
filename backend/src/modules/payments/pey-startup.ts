import type { PeyProvider } from "./pey.provider.js";

export interface StartupLog {
  info(obj: object, msg: string): void;
  warn(obj: object, msg: string): void;
  error(obj: object, msg: string): void;
}

/**
 * Valida la API key una sola vez al arrancar en modo Pey. Nunca lanza ni imprime la llave:
 * solo registra el resultado para que el operador lo vea en los logs de Render.
 */
export async function checkPeyApiKeyAtStartup(
  provider: Pick<PeyProvider, "checkApiKey">,
  log: StartupLog,
): Promise<"accepted" | "rejected" | "unchecked"> {
  let result: "accepted" | "rejected" | "unchecked" = "unchecked";
  try {
    result = await provider.checkApiKey();
  } catch {
    result = "unchecked";
  }
  if (result === "accepted") log.info({ peyApiKey: result }, "API key de Pey aceptada");
  else if (result === "rejected") log.error({ peyApiKey: result }, "API key de Pey rechazada: los cobros reales fallarán");
  else log.warn({ peyApiKey: result }, "No se pudo comprobar la API key de Pey; se reintentará al cobrar");
  return result;
}
