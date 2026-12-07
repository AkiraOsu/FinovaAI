import { describe, expect, it } from "vitest";
import { addDays, cdmxParts, periodRange } from "../src/modules/stats/stats.service.js";

describe("fechas en zona horaria de la Ciudad de México", () => {
  // 2026-12-07 03:30 UTC = 2026-12-06 21:30 en CDMX (domingo).
  const now = new Date("2026-12-07T03:30:00Z");

  it("convierte a fecha local de CDMX", () => {
    expect(cdmxParts(now)).toEqual({ date: "2026-12-06", hour: 21, weekday: 0 });
  });

  it("calcula hoy, semana (lunes a hoy) y mes pasado", () => {
    expect(periodRange("today", now)).toEqual({ from: "2026-12-06", to: "2026-12-07" });
    expect(periodRange("this_week", now)).toEqual({ from: "2026-11-30", to: "2026-12-07" });
    expect(periodRange("last_week", now)).toEqual({ from: "2026-11-23", to: "2026-11-30" });
    expect(periodRange("last_month", now)).toEqual({ from: "2026-11-01", to: "2026-12-01" });
  });

  it("maneja cambio de año", () => {
    const jan = new Date("2027-01-02T18:00:00Z");
    expect(periodRange("last_month", jan)).toEqual({ from: "2026-12-01", to: "2027-01-01" });
    expect(addDays("2026-12-31", 1)).toBe("2027-01-01");
  });
});
