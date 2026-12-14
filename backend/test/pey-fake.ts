/** Pey falso y programable para pruebas. Sin red: solo las formas del contrato documentado. */
export type PeyMode = "ok" | "down" | "limit";

export class ProgrammablePey {
  mode: PeyMode = "ok";
  createDelayMs = 0;
  calls: { method: string; url: string }[] = [];
  paid = new Map<string, { id: string; amount: number; datePaid: number }[]>();
  /** Pey rechaza la llave si no coincide. */
  validKey = "sk_test_finova";
  private n = 0;

  count(re: RegExp) {
    return this.calls.filter((c) => re.test(`${c.method} ${c.url}`)).length;
  }

  pay(qrId: string, id: string, amountMxn: number) {
    const list = this.paid.get(qrId) ?? [];
    list.push({ id, amount: amountMxn, datePaid: Math.floor(Date.now() / 1000) });
    this.paid.set(qrId, list);
  }

  fetch: typeof fetch = async (input, init) => {
    const url = String(input);
    const method = init?.method ?? "GET";
    this.calls.push({ method, url });
    const headers = (init?.headers ?? {}) as Record<string, string>;
    if (this.mode === "limit") {
      return json(429, { error: { message: "API call limit reached for the current period", type: "CALL_LIMIT_REACHED", requestId: "req_429" } });
    }
    if (this.mode === "down") return json(500, { error: { message: "boom", type: "INTERNAL", requestId: "req_500" } });
    if (headers.Authorization !== `Bearer ${this.validKey}`) {
      return json(401, { error: { message: "Unauthorized", type: "UNAUTHORIZED", requestId: "req_401" } });
    }
    if (url.endsWith("/codi/qr") && method === "POST") {
      if (this.createDelayMs) await new Promise((r) => setTimeout(r, this.createDelayMs));
      this.n += 1;
      return json(201, { id: `IDC${String(this.n).padStart(20, "0")}`, qrString: `{"IDC":"${this.n}"}` });
    }
    if (url.includes("/transaction/api-key") && method === "GET") return json(200, { items: [], nextToken: null });
    const m = url.match(/\/transaction\/codi\/qr\/([^?]+)/);
    if (m) {
      const items = (this.paid.get(decodeURIComponent(m[1]!)) ?? []).map((p) => ({
        id: p.id,
        status: "PAID",
        amount: p.amount,
        currency: "MXN",
        dateCreated: p.datePaid,
        datePaid: p.datePaid,
      }));
      return json(200, { items, nextToken: null });
    }
    return json(404, { error: { message: "Not found", type: "NOT_FOUND", requestId: "req_404" } });
  };
}

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
