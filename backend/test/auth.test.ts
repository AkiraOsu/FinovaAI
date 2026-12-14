import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { auth, makeApp } from "./helpers.js";

let t: Awaited<ReturnType<typeof makeApp>>;
beforeAll(async () => {
  t = await makeApp();
});
afterAll(async () => t.close());

describe("autenticación", () => {
  const email = "luis@negocio.mx";

  it("registra, rechaza correo duplicado y valida contraseña", async () => {
    const ok = await t.app.inject({
      method: "POST",
      url: "/v1/auth/register",
      payload: { email, password: "Segura2024", fullName: "Luis Gómez" },
    });
    expect(ok.statusCode).toBe(201);
    expect(ok.json().user.email).toBe(email);

    const dup = await t.app.inject({
      method: "POST",
      url: "/v1/auth/register",
      payload: { email: "LUIS@negocio.mx", password: "Segura2024", fullName: "Luis" },
    });
    expect(dup.statusCode).toBe(409);
    expect(dup.json().error.code).toBe("EMAIL_TAKEN");

    const weak = await t.app.inject({
      method: "POST",
      url: "/v1/auth/register",
      payload: { email: "otro@negocio.mx", password: "corta", fullName: "Otro" },
    });
    expect(weak.statusCode).toBe(400);
    expect(weak.json().error.code).toBe("VALIDATION_ERROR");
  });

  it("login con mensaje genérico ante credenciales incorrectas", async () => {
    const bad = await t.app.inject({ method: "POST", url: "/v1/auth/login", payload: { email, password: "Mala12345" } });
    expect(bad.statusCode).toBe(401);
    const none = await t.app.inject({
      method: "POST",
      url: "/v1/auth/login",
      payload: { email: "nadie@x.mx", password: "Mala12345" },
    });
    expect(none.json().error.message).toBe(bad.json().error.message);
  });

  it("rota el refresh token y revoca todo si se reutiliza uno viejo", async () => {
    const login = await t.app.inject({ method: "POST", url: "/v1/auth/login", payload: { email, password: "Segura2024" } });
    const first = login.json().refreshToken;
    const r1 = await t.app.inject({ method: "POST", url: "/v1/auth/refresh", payload: { refreshToken: first } });
    expect(r1.statusCode).toBe(200);
    const second = r1.json().refreshToken;
    expect(second).not.toBe(first);

    // Dos pestañas a la vez: dentro de 30 s el mismo token aún sirve y nadie pierde su sesión.
    const twin = await t.app.inject({ method: "POST", url: "/v1/auth/refresh", payload: { refreshToken: first } });
    expect(twin.statusCode).toBe(200);
    await t.db.query("UPDATE refresh_tokens SET rotated_at = now() - interval '31 seconds' WHERE rotated_at IS NOT NULL");

    const reuse = await t.app.inject({ method: "POST", url: "/v1/auth/refresh", payload: { refreshToken: first } });
    expect(reuse.statusCode).toBe(401);
    // Tras detectar reutilización, el token nuevo también queda revocado.
    const after = await t.app.inject({ method: "POST", url: "/v1/auth/refresh", payload: { refreshToken: second } });
    expect(after.statusCode).toBe(401);
  });

  it("cerrar sesión invalida también el token recién rotado", async () => {
    const login = await t.app.inject({ method: "POST", url: "/v1/auth/login", payload: { email, password: "Segura2024" } });
    const old = login.json().refreshToken;
    const r = await t.app.inject({ method: "POST", url: "/v1/auth/refresh", payload: { refreshToken: old } });
    await t.app.inject({ method: "POST", url: "/v1/auth/logout", payload: { refreshToken: r.json().refreshToken } });
    const again = await t.app.inject({ method: "POST", url: "/v1/auth/refresh", payload: { refreshToken: old } });
    expect(again.statusCode).toBe(401);
  });

  it("protege rutas y pide configurar el negocio", async () => {
    expect((await t.app.inject({ method: "GET", url: "/v1/me" })).statusCode).toBe(401);
    const login = await t.app.inject({ method: "POST", url: "/v1/auth/login", payload: { email, password: "Segura2024" } });
    const token = login.json().accessToken;
    const me = await t.app.inject({ method: "GET", url: "/v1/me", headers: auth(token) });
    expect(me.json().business).toBeNull();
    const charges = await t.app.inject({ method: "GET", url: "/v1/charges", headers: auth(token) });
    expect(charges.statusCode).toBe(409);
    expect(charges.json().error.code).toBe("BUSINESS_SETUP_REQUIRED");
  });

  it("restablece la contraseña con un token de un solo uso", async () => {
    const forgot = await t.app.inject({ method: "POST", url: "/v1/auth/password/forgot", payload: { email } });
    const token = forgot.json().devResetToken as string;
    expect(token).toBeTruthy();
    const reset = await t.app.inject({
      method: "POST",
      url: "/v1/auth/password/reset",
      payload: { token, password: "NuevaClave99" },
    });
    expect(reset.statusCode).toBe(204);
    const again = await t.app.inject({
      method: "POST",
      url: "/v1/auth/password/reset",
      payload: { token, password: "OtraClave99" },
    });
    expect(again.statusCode).toBe(400);
    const login = await t.app.inject({ method: "POST", url: "/v1/auth/login", payload: { email, password: "NuevaClave99" } });
    expect(login.statusCode).toBe(200);
  });
});
