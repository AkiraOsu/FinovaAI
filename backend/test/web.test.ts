import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { brotliCompressSync, brotliDecompressSync } from "node:zlib";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildApp } from "../src/app.js";
import { loadEnv } from "../src/config/env.js";
import { createDb } from "../src/db/db.js";

const HTML = "<!DOCTYPE html><title>FINOVA AI</title>";
const MAIN_JS = `console.log("${"finova ".repeat(300)}");`;
const BROWSER = { accept: "text/html,application/xhtml+xml,*/*;q=0.8" };
const NOT_FOUND = { error: { code: "NOT_FOUND", message: "Ruta no encontrada" } };

async function makeWebApp(webRoot: string) {
  const env = loadEnv({ NODE_ENV: "test", JWT_SECRET: "test-secret-test-secret-test-secret-1234" });
  const db = await createDb({ pgliteDir: "memory" });
  const { app } = await buildApp(env, db, { logger: false, assistantEnabled: false, webRoot });
  await app.ready();
  return { app, close: async () => (await app.close(), await db.close()) };
}

describe("versión web servida por el backend", () => {
  let dir: string;
  let web: Awaited<ReturnType<typeof makeWebApp>>;

  beforeAll(async () => {
    dir = mkdtempSync(join(tmpdir(), "finova-web-"));
    const root = join(dir, "public");
    mkdirSync(join(root, "canvaskit"), { recursive: true });
    mkdirSync(join(root, "icons"));
    writeFileSync(join(dir, "secreto.txt"), "no se publica");
    writeFileSync(join(root, ".env"), "JWT_SECRET=no-se-publica");
    writeFileSync(join(root, "index.html"), HTML);
    writeFileSync(join(root, "index.html.br"), brotliCompressSync(HTML));
    writeFileSync(join(root, "main.dart.js"), MAIN_JS);
    writeFileSync(join(root, "main.dart.js.br"), brotliCompressSync(MAIN_JS));
    writeFileSync(join(root, "canvaskit", "canvaskit.wasm"), Buffer.from([0, 97, 115, 109]));
    writeFileSync(join(root, "icons", "Icon-192.png"), "png");
    web = await makeWebApp(root);
  });

  afterAll(async () => {
    await web.close();
    rmSync(dir, { recursive: true, force: true });
  });

  const get = (url: string, headers: Record<string, string> = {}) => web.app.inject({ method: "GET", url, headers });

  it("GET / entrega index.html con encabezados de seguridad y revalidación", async () => {
    for (const encoding of ["identity", "br"]) {
      const res = await get("/", { ...BROWSER, "accept-encoding": encoding });
      expect(res.statusCode).toBe(200);
      expect(res.headers["content-type"]).toMatch(/^text\/html/);
      expect(res.headers["cache-control"]).toBe("no-cache");
      expect(res.headers.etag).toBeTruthy();
      expect(res.headers["x-content-type-options"]).toBe("nosniff");
      expect(res.headers["referrer-policy"]).toBe("strict-origin-when-cross-origin");
      expect(res.headers["content-security-policy"]).toContain("frame-ancestors 'none'");
      expect(res.headers["content-security-policy"]).toContain("'wasm-unsafe-eval'");
    }
  });

  it("las pantallas de la app abren index.html solo si las pide un navegador", async () => {
    for (const url of ["/login", "/charge/abc/qr", "/activity/123?x=1"]) {
      const page = await get(url, BROWSER);
      expect(page.statusCode).toBe(200);
      expect(page.body).toBe(HTML);

      const api = await get(url, { accept: "application/json" });
      expect(api.statusCode).toBe(404);
      expect(api.json()).toEqual(NOT_FOUND);
    }
    const post = await web.app.inject({ method: "POST", url: "/login", headers: BROWSER });
    expect(post.statusCode).toBe(404);
    expect(post.json()).toEqual(NOT_FOUND);
  });

  it("las rutas desconocidas de /v1 siguen respondiendo 404 en JSON", async () => {
    for (const url of ["/v1", "/v1/", "/v1/unknown", "/v1/unknown?x=1", "/%761/unknown", "//v1/config"]) {
      const res = await get(url, BROWSER);
      expect(res.statusCode, url).toBe(404);
      expect(res.json()).toEqual(NOT_FOUND);
    }
  });

  it("/health y /v1/config no cambian", async () => {
    expect((await get("/health", BROWSER)).json()).toEqual({ ok: true });
    expect((await get("/v1/config", BROWSER)).json()).toMatchObject({ paymentsMode: "simulation", isSimulation: true });
  });

  it("entrega cada archivo con su tipo, comprimido si el navegador lo acepta", async () => {
    const plain = await get("/main.dart.js", { "accept-encoding": "identity" });
    expect(plain.headers["content-type"]).toMatch(/javascript/);
    expect(plain.headers["content-encoding"]).toBeUndefined();
    expect(plain.body).toBe(MAIN_JS);

    const br = await get("/main.dart.js", { "accept-encoding": "gzip, br" });
    expect(br.headers["content-encoding"]).toBe("br");
    expect(br.headers["content-type"]).toMatch(/javascript/);
    expect(br.headers.vary).toMatch(/accept-encoding/i);
    expect(brotliDecompressSync(br.rawPayload).toString()).toBe(MAIN_JS);

    // Sin application/wasm el navegador no puede compilar CanvasKit mientras lo baja.
    const wasm = await get("/canvaskit/canvaskit.wasm", { "accept-encoding": "br" });
    expect(wasm.statusCode).toBe(200);
    expect(wasm.headers["content-type"]).toBe("application/wasm");
  });

  it("revalida con ETag y guarda los iconos un día", async () => {
    const first = await get("/main.dart.js");
    const again = await get("/main.dart.js", { "if-none-match": first.headers.etag as string });
    expect(again.statusCode).toBe(304);
    expect((await get("/icons/Icon-192.png")).headers["cache-control"]).toBe("public, max-age=86400");
  });

  it("no entrega archivos ocultos ni fuera de la carpeta", async () => {
    const urls = [
      "/.env",
      "/%2eenv",
      "/../secreto.txt",
      "/..%2fsecreto.txt",
      "/icons/../../secreto.txt",
      "/icons/..%2f..%2fsecreto.txt",
      "/..%5csecreto.txt",
      "/%2e%2e/secreto.txt",
      "/main.dart.js%00.png",
    ];
    for (const url of urls) {
      for (const headers of [BROWSER, { accept: "*/*" }]) {
        const res = await get(url, headers);
        expect([400, 403, 404], url).toContain(res.statusCode);
        expect(res.body).not.toContain("no-se-publica");
        expect(res.body).not.toContain("no se publica");
      }
    }
    expect((await get("/no-existe.js", BROWSER)).json()).toEqual(NOT_FOUND);
    expect((await get("/icons/", { accept: "*/*" })).statusCode).toBe(404);
  });

  it("los archivos no gastan el límite de solicitudes de la API", async () => {
    const before = Number((await get("/v1/config")).headers["x-ratelimit-remaining"]);
    for (let i = 0; i < 320; i += 1) expect((await get("/main.dart.js")).statusCode).toBe(200);
    const after = await get("/v1/config");
    expect(after.statusCode).toBe(200);
    expect(Number(after.headers["x-ratelimit-remaining"])).toBe(before - 1);
  });
});

it("sin backend/public el servidor arranca y GET / responde el 404 en JSON", async () => {
  const web = await makeWebApp(join(tmpdir(), "finova-no-existe"));
  const res = await web.app.inject({ method: "GET", url: "/", headers: BROWSER });
  expect(res.statusCode).toBe(404);
  expect(res.json()).toEqual(NOT_FOUND);
  expect((await web.app.inject({ method: "GET", url: "/health" })).json()).toEqual({ ok: true });
  await web.close();
});
