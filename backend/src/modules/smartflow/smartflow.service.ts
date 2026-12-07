import { randomUUID } from "node:crypto";
import { formatMxn } from "../../lib/money.js";
import type { AuditService } from "../audit/audit.service.js";
import { GOAL_LABELS, type GoalPeriod } from "../goals/goals.service.js";
import { type ParsedItem, amountsInText, clampConcept, parseIntent } from "./smartflow.parser.js";

/**
 * FINOVA AI SmartFlow: convierte una instrucción en una PROPUESTA. Nunca crea cobros ni metas.
 * El comerciante confirma la propuesta en la app y entonces la app llama a POST /v1/charges o PUT /v1/goals
 * con su propia sesión. Este servicio no tiene acceso a ChargesService: no puede generar un cobro.
 */
export const MAX_PROPOSAL_CENTS = 10_000_000;

export interface ChargeProposal {
  kind: "charge";
  /** Se usa como Idempotency-Key al confirmar: confirmar dos veces genera un solo cobro. */
  id: string;
  amountCents: number;
  concept: string;
  items: ParsedItem[];
  summary: string;
}

export interface GoalProposal {
  kind: "goal";
  id: string;
  period: GoalPeriod;
  targetCents: number;
  summary: string;
}

export type Proposal = ChargeProposal | GoalProposal;

export type InterpretResult =
  | { status: "proposal"; proposal: Proposal; message: string }
  | { status: "needs_info"; message: string }
  | { status: "not_understood"; message: string };

export class SmartFlowService {
  constructor(private readonly audit: AuditService) {}

  /** Intérprete por reglas: rápido, sin IA y sin inventar montos. */
  async interpret(businessId: string, text: string): Promise<InterpretResult> {
    const parsed = parseIntent(text);
    if (!parsed) {
      return {
        status: "not_understood",
        message: "No identifiqué un cobro ni una meta. Prueba con \"Cobra 185 pesos por dos cafés\" o \"Quiero vender $5,000 esta semana\".",
      };
    }
    if (parsed.kind === "incomplete" || parsed.kind === "conflict") return { status: "needs_info", message: parsed.message };
    const proposal =
      parsed.kind === "charge"
        ? this.chargeProposal(parsed.amountCents, parsed.concept, parsed.items)
        : this.goalProposal(parsed.period, parsed.targetCents);
    if ("error" in proposal) return { status: "needs_info", message: proposal.error };
    await this.logProposal(businessId, proposal, "rules");
    return { status: "proposal", proposal, message: proposal.summary };
  }

  chargeProposal(amountCents: number, concept: string, items: ParsedItem[]): ChargeProposal | { error: string } {
    if (!Number.isInteger(amountCents) || amountCents < 1) return { error: "El monto debe ser mayor a cero." };
    if (amountCents > MAX_PROPOSAL_CENTS) return { error: `El monto máximo por cobro es ${formatMxn(MAX_PROPOSAL_CENTS)}.` };
    const c = clampConcept(concept);
    const detail = items.length
      ? ` (${items.map((i) => `${i.quantity} × ${formatMxn(i.unitPriceCents)} ${i.description}`).join(", ")})`
      : "";
    return {
      kind: "charge",
      id: randomUUID(),
      amountCents,
      concept: c,
      items,
      summary: `Cobro de ${formatMxn(amountCents)}${c ? ` por "${c}"` : ""}${detail}. Confírmalo para generar el QR CoDi.`,
    };
  }

  goalProposal(period: GoalPeriod, targetCents: number): GoalProposal | { error: string } {
    if (!Number.isInteger(targetCents) || targetCents < 100) return { error: "La meta debe ser de al menos $1.00." };
    if (targetCents > 100_000_000_00) return { error: "Esa meta es demasiado alta." };
    return {
      kind: "goal",
      id: randomUUID(),
      period,
      targetCents,
      summary: `Meta de ventas de ${formatMxn(targetCents)} para ${GOAL_LABELS[period]}. Confírmala para guardarla.`,
    };
  }

  /**
   * Propuesta construida por Claude. Cada precio y total debe aparecer en el mensaje del comerciante:
   * así el modelo no puede inventar un precio.
   */
  fromModel(
    message: string,
    input:
      | { kind: "charge"; concept: string; items?: { description: string; quantity: number; unitPriceMxn: number }[]; totalMxn?: number }
      | { kind: "goal"; period: GoalPeriod; targetMxn: number },
  ): Proposal | { error: string } {
    const mentioned = new Set(amountsInText(message));
    const cents = (mxn: number) => Math.round(mxn * 100);
    if (input.kind === "goal") {
      if (!mentioned.has(cents(input.targetMxn))) return { error: "Ese monto no aparece en el mensaje. Pregunta al comerciante cuánto quiere vender." };
      return this.goalProposal(input.period, cents(input.targetMxn));
    }
    const items: ParsedItem[] = (input.items ?? []).map((i) => ({
      description: i.description.trim().slice(0, 30),
      quantity: i.quantity,
      unitPriceCents: cents(i.unitPriceMxn),
    }));
    for (const i of items) {
      if (!mentioned.has(i.unitPriceCents)) {
        return { error: `El precio de "${i.description}" no aparece en el mensaje. Pregunta al comerciante el precio.` };
      }
    }
    const itemsTotal = items.reduce((s, i) => s + i.quantity * i.unitPriceCents, 0);
    if (input.totalMxn !== undefined) {
      const total = cents(input.totalMxn);
      if (!mentioned.has(total)) return { error: "Ese total no aparece en el mensaje. Pregunta al comerciante el monto." };
      if (items.length && total !== itemsTotal) {
        return { error: `El total (${formatMxn(total)}) no coincide con la suma de artículos (${formatMxn(itemsTotal)}). Pregunta cuál cobrar.` };
      }
      return this.chargeProposal(total, input.concept, items);
    }
    if (!items.length) return { error: "Falta el monto. Pregunta al comerciante de cuánto es el cobro." };
    return this.chargeProposal(itemsTotal, input.concept, items);
  }

  async logProposal(businessId: string, p: Proposal, via: "rules" | "claude") {
    await this.audit.record({
      businessId,
      actor: { type: "system", id: `smartflow-${via}` },
      action: "smartflow.proposed",
      entityType: "smartflow",
      entityId: p.id,
      details: p.kind === "charge" ? { kind: p.kind, amountCents: p.amountCents, concept: p.concept } : { kind: p.kind, period: p.period, targetCents: p.targetCents },
    });
  }
}
