/**
 * Todo el dinero se guarda en centavos (enteros) para evitar errores de punto flotante.
 * Pey trabaja en MXN con decimales (p. ej. 102.5), así que convertimos solo en la frontera con su API.
 */
export const toCents = (mxn: number): number => Math.round(mxn * 100);
export const toMxn = (cents: number): number => Math.round(cents) / 100;

export function formatMxn(cents: number): string {
  return new Intl.NumberFormat("es-MX", { style: "currency", currency: "MXN" }).format(toMxn(cents));
}
