import { describe, expect, it } from "vitest";
import { PeyProvider } from "../src/modules/payments/pey.provider.js";
import { checkPeyApiKeyAtStartup } from "../src/modules/payments/pey-startup.js";
import { loadEnv } from "../src/config/env.js";
import { ProgrammablePey } from "./pey-fake.js";

const KEY = "sk_test_finova";
const mkLog = () => {
  const lines: string[] = [];
  const f = (level: string) => (o: unknown, m?: string) => lines.push(`${level} ${JSON.stringify(o)} ${m ?? ""}`);
  return { lines, log: { info: f("info"), warn: f("warn"), error: f("error") } };
};

describe("validación de la API key de Pey al arrancar", () => {
  it("llave aceptada: un solo GET /transaction/api-key y se registra aceptada", async () => {
    const pey = new ProgrammablePey();
    const { lines, log } = mkLog();
    const r = await checkPeyApiKeyAtStartup(new PeyProvider(KEY, "https://api.pey.mx", pey.fetch), log);
    expect(r).toBe("accepted");
    expect(pey.calls).toEqual([{ method: "GET", url: "https://api.pey.mx/transaction/api-key" }]);
    expect(lines.join("\n")).toMatch(/aceptada/i);
  });

  it("llave rechazada (401): se registra rechazada y no lanza", async () => {
    const pey = new ProgrammablePey();
    pey.validKey = "otra";
    const { lines, log } = mkLog();
    const r = await checkPeyApiKeyAtStartup(new PeyProvider(KEY, "https://api.pey.mx", pey.fetch), log);
    expect(r).toBe("rejected");
    expect(lines.join("\n")).toMatch(/rechazada/i);
    expect(lines.join("\n")).not.toContain(KEY);
  });

  it.each(["down", "limit"] as const)("Pey en modo %s: no se pudo comprobar, sin lanzar", async (mode) => {
    const pey = new ProgrammablePey();
    pey.mode = mode;
    const { lines, log } = mkLog();
    const r = await checkPeyApiKeyAtStartup(new PeyProvider(KEY, "https://api.pey.mx", pey.fetch), log);
    expect(r).toBe("unchecked");
    expect(lines.join("\n")).toMatch(/no se pudo comprobar/i);
    expect(lines.join("\n")).not.toContain(KEY);
  });

  it("error de red: no se pudo comprobar, sin lanzar y sin imprimir la llave", async () => {
    const { lines, log } = mkLog();
    const prov = new PeyProvider(KEY, "https://api.pey.mx", async () => {
      throw new Error(`fallo con Bearer ${KEY}`);
    });
    expect(await checkPeyApiKeyAtStartup(prov, log)).toBe("unchecked");
    expect(lines.join("\n")).not.toContain(KEY);
  });
});

describe("configuración del barrido", () => {
  it("valores por defecto", () => {
    const env = loadEnv({ JWT_SECRET: "x".repeat(32) });
    expect(env.PEY_SWEEP_INTERVAL_SECONDS).toBe(120);
    expect(env.PEY_SWEEP_LOOKBACK_HOURS).toBe(72);
    expect(env.PEY_SWEEP_BATCH_SIZE).toBe(15);
  });
});
