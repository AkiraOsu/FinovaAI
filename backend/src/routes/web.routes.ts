import { existsSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import fastifyStatic from "@fastify/static";
import type { FastifyInstance } from "fastify";

/** backend/public en desarrollo y /app/public en la imagen de Docker. */
const DEFAULT_WEB_ROOT = fileURLToPath(new URL("../../public", import.meta.url));

/**
 * Orígenes que usa la versión web de Flutter: los propios y fonts.gstatic.com,
 * de donde google_fonts baja Inter. CanvasKit se sirve desde aquí y necesita
 * 'wasm-unsafe-eval'. Flutter crea etiquetas <style>, por eso 'unsafe-inline'.
 */
const CONTENT_SECURITY_POLICY = [
  "default-src 'self'",
  "script-src 'self' 'wasm-unsafe-eval'",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob:",
  "font-src 'self' data:",
  "connect-src 'self' https://fonts.gstatic.com",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
].join("; ");

/**
 * Sirve la versión web de la app desde el mismo origen que la API.
 * Sin una compilación en `root`, el servidor arranca igual y solo queda la API.
 */
export async function webRoutes(app: FastifyInstance, root: string = DEFAULT_WEB_ROOT) {
  if (!existsSync(join(root, "index.html"))) {
    app.log.info({ root }, "Sin versión web: solo se sirve la API");
    return;
  }

  await app.register(fastifyStatic, {
    root,
    serve: false,
    // scripts/build-web.sh deja un archivo .br junto a cada archivo grande.
    preCompressed: true,
    dotfiles: "ignore",
    cacheControl: false,
    setHeaders: (reply, path) => {
      // Flutter no pone huella en los nombres: el navegador revalida con ETag.
      const isIcon = /[\\/]icons[\\/]/.test(path);
      reply.header("cache-control", isIcon ? "public, max-age=86400" : "no-cache");
      reply.header("x-content-type-options", "nosniff");
      reply.header("referrer-policy", "strict-origin-when-cross-origin");
      if (/\.html(\.br)?$/.test(path)) reply.header("content-security-policy", CONTENT_SECURITY_POLICY);
    },
  });

  // Los archivos no cuentan para el límite de solicitudes de la API.
  app.get<{ Params: { "*": string } }>("/*", { config: { rateLimit: false } }, (req, reply) => {
    const path = req.params["*"];
    // También //v1/...: una dirección de API mal armada no debe recibir HTML.
    if (/^\/*v1(\/|$)/.test(path)) return reply.callNotFound();
    if (path === "" || isClientRoute(path, req.headers.accept)) return reply.sendFile("index.html");
    // Si el archivo no existe, responde el 404 en JSON de siempre.
    return reply.sendFile(path);
  });
}

/** Una pantalla de la app (/login), no un archivo (/main.dart.js, /.env). */
function isClientRoute(path: string, accept = ""): boolean {
  const lastSegment = path.slice(path.lastIndexOf("/") + 1);
  return accept.includes("text/html") && !lastSegment.includes(".");
}
