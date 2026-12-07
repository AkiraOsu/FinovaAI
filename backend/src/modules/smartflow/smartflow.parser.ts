/**
 * Intérprete determinista de instrucciones de cobro y de metas en español de México.
 * Solo usa números que aparecen en el texto: si falta el monto, lo pide en vez de suponerlo.
 *
 *   "Cobra 185 pesos por dos cafés y un sándwich"        → cobro de $185.00, concepto "Dos cafés y un sándwich"
 *   "Cóbrale 2 cafés de 45 y un sándwich de 95"           → cobro de $185.00 (2 × 45 + 1 × 95)
 *   "Quiero vender $5,000 esta semana"                    → meta semanal de $5,000.00
 */
export interface ParsedItem {
  description: string;
  quantity: number;
  unitPriceCents: number;
}

export type ParsedIntent =
  | { kind: "charge"; amountCents: number; concept: string; items: ParsedItem[] }
  | { kind: "goal"; period: "day" | "week" | "month"; targetCents: number }
  | { kind: "incomplete"; intent: "charge" | "goal"; message: string }
  | { kind: "conflict"; intent: "charge"; message: string; statedCents: number; itemsCents: number }
  | null;

export const MAX_CONCEPT = 40;

const QTY_WORDS: Record<string, number> = {
  un: 1, una: 1, uno: 1, dos: 2, tres: 3, cuatro: 4, cinco: 5, seis: 6, siete: 7, ocho: 8, nueve: 9, diez: 10,
};

export const normalize = (s: string) =>
  s
    .toLowerCase()
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/\s+/g, " ")
    .trim();

/** Solo órdenes al inicio de la frase: "¿cuál fue mi último cobro?" es una pregunta, no un cobro. */
const CHARGE_TRIGGER =
  /^(?:(?:oye|por favor|porfa|finova|ok)[, ]+)*(?:cobra|cobrale|cobrales|cobrame|genera(?:r)? (?:un )?cobro|haz(?:me)? (?:un )?cobro|nuevo cobro|cobro de|cobro por)\b/;
const GOAL_TRIGGER = /\b(meta|objetivo|quiero vender|quiero llegar a|vender)\b/;

/** Convierte "1,250.50", "1250,5", "5 mil" o "2.5 mil" en centavos. */
export function moneyToCents(raw: string, thousands = false): number | null {
  let s = raw.replace(/\s/g, "");
  if (/^\d{1,3}(,\d{3})+(\.\d{1,2})?$/.test(s)) s = s.replace(/,/g, "");
  else if (/^\d+,\d{1,2}$/.test(s)) s = s.replace(",", ".");
  else if (/^\d{1,3}(\.\d{3})+$/.test(s)) s = s.replace(/\./g, "");
  if (!/^\d+(\.\d{1,2})?$/.test(s) && !(thousands && /^\d+(\.\d+)?$/.test(s))) return null;
  const n = Number(s) * (thousands ? 1000 : 1);
  if (!Number.isFinite(n) || n <= 0) return null;
  return Math.round(n * 100);
}

const NUM = String.raw`\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:[.,]\d{1,2})?`;
const MONEY = new RegExp(String.raw`\$?\s?(${NUM})(\s?mil\b)?(?:\s?(?:pesos|peso|mxn|varos))?`, "g");
const ITEM = new RegExp(
  String.raw`\b(\d{1,2}|un|una|uno|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez)\s+([a-zñ][a-zñ ]{1,30}?)\s+(?:de|a|en|por)\s+\$?\s?(${NUM})(?:\s?(?:pesos|mxn))?(?:\s?(?:c\/u|cada uno|cada una|cu))?`,
  "g",
);

/** Todos los montos que aparecen en el texto, en centavos. Se usa para verificar lo que proponga la IA. */
export function amountsInText(text: string): number[] {
  const out: number[] = [];
  for (const m of normalize(text).matchAll(MONEY)) {
    const cents = moneyToCents(m[1]!, Boolean(m[2]));
    if (cents !== null) out.push(cents);
  }
  return out;
}

export function parseIntent(text: string): ParsedIntent {
  const q = normalize(text);
  if (!q) return null;
  if (CHARGE_TRIGGER.test(q)) return parseCharge(q, text);
  // Una meta necesita un monto; sin él es una pregunta ("¿cómo voy con mi meta?") y la responde el asistente.
  if (GOAL_TRIGGER.test(q) && amountsInText(q).length) return parseGoal(q);
  return null;
}

function parseCharge(q: string, original: string): ParsedIntent {
  // Para conservar acentos: palabra sin acentos → palabra como la escribió el comerciante.
  const spelling = new Map(original.toLowerCase().split(/[^\p{L}]+/u).filter(Boolean).map((w) => [normalize(w), w]));
  const items: ParsedItem[] = [];
  for (const m of q.matchAll(ITEM)) {
    const qty = QTY_WORDS[m[1]!] ?? Number(m[1]);
    const price = moneyToCents(m[3]!);
    const description = m[2]!
      .replace(/^(de|del|la|el|los|las)\s+/, "")
      .trim()
      .split(" ")
      .map((w) => spelling.get(w) ?? w)
      .join(" ");
    if (!qty || !price || !description) continue;
    items.push({ description, quantity: qty, unitPriceCents: price });
  }

  // Monto declarado: el primer número que no forma parte de un artículo.
  let rest = q;
  for (const m of q.matchAll(ITEM)) rest = rest.replace(m[0], " ");
  const after = rest.replace(CHARGE_TRIGGER, " ");
  const stated = [...after.matchAll(MONEY)]
    .map((m) => ({ m, cents: moneyToCents(m[1]!, Boolean(m[2])) }))
    .filter((x) => x.cents !== null && !isQuantityWord(after, x.m));
  const statedCents = stated[0]?.cents ?? null;

  if (items.length) {
    const itemsCents = items.reduce((s, i) => s + i.quantity * i.unitPriceCents, 0);
    if (statedCents !== null && statedCents !== itemsCents) {
      return {
        kind: "conflict",
        intent: "charge",
        statedCents,
        itemsCents,
        message: "El total que mencionaste no coincide con la suma de los artículos. ¿Cuál cobro?",
      };
    }
    return { kind: "charge", amountCents: itemsCents, concept: conceptFromItems(items), items };
  }

  if (statedCents === null) {
    return { kind: "incomplete", intent: "charge", message: "¿De cuánto es el cobro? Por ejemplo: \"Cobra 185 pesos por dos cafés\"." };
  }
  return { kind: "charge", amountCents: statedCents, concept: conceptAfterAmount(original, stated[0]!.m), items: [] };
}

function parseGoal(q: string): ParsedIntent {
  const period: "day" | "week" | "month" = /\b(hoy|dia|diaria)\b/.test(q)
    ? "day"
    : /\b(mes|mensual)\b/.test(q)
      ? "month"
      : "week";
  const m = [...q.matchAll(MONEY)].map((x) => moneyToCents(x[1]!, Boolean(x[2]))).find((c) => c !== null);
  if (!m) {
    return { kind: "incomplete", intent: "goal", message: "¿Cuánto quieres vender? Por ejemplo: \"Quiero vender $5,000 esta semana\"." };
  }
  return { kind: "goal", period, targetCents: m };
}

/** "dos cafés" no es un monto: descarta números seguidos de un artículo sin precio. */
function isQuantityWord(text: string, m: RegExpMatchArray): boolean {
  if (m[0].includes("$") || /pesos|mxn|mil/.test(m[0])) return false;
  const tail = text.slice((m.index ?? 0) + m[0].length);
  return /^\s+(cafes?|tacos?|tortas?|piezas?|productos?|articulos?|kilos?|kg|litros?|panes?|refrescos?|aguas?)\b/.test(tail);
}

function conceptFromItems(items: ParsedItem[]): string {
  const parts = items.map((i) => `${i.quantity} ${i.description}`);
  const text = parts.length > 1 ? `${parts.slice(0, -1).join(", ")} y ${parts.at(-1)}` : parts[0]!;
  return clampConcept(text);
}

/** Toma el texto original después del monto, sin "pesos" ni la preposición inicial. */
function conceptAfterAmount(original: string, m: RegExpMatchArray): string {
  // Ubica el mismo número en el texto original (con acentos) para conservar la ortografía.
  const digits = m[1]!;
  const idx = original.toLowerCase().indexOf(digits.toLowerCase());
  let tail = idx >= 0 ? original.slice(idx + digits.length) : "";
  tail = tail
    .replace(/^\s*(mil\b)?\s*(pesos|peso|mxn|varos)?\s*/i, "")
    .replace(/^(por|de|del|para|en|concepto:?)\s+/i, "")
    .replace(/[.!?]+$/, "")
    .trim();
  return clampConcept(tail);
}

export function clampConcept(text: string): string {
  const clean = text.replace(/\s+/g, " ").trim();
  if (!clean) return "";
  const capped = clean.charAt(0).toUpperCase() + clean.slice(1);
  if (capped.length <= MAX_CONCEPT) return capped;
  const cut = capped.slice(0, MAX_CONCEPT);
  const space = cut.lastIndexOf(" ");
  return (space > 20 ? cut.slice(0, space) : cut).trim();
}
