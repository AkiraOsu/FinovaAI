import { mkdirSync } from "node:fs";
import pg from "pg";
import { PGlite } from "@electric-sql/pglite";

/** Interfaz mínima común entre PostgreSQL (pg) y PGlite. Los repositorios solo dependen de esto. */
export interface Queryable {
  query<T = Record<string, unknown>>(sql: string, params?: unknown[]): Promise<T[]>;
}

export interface Db extends Queryable {
  /** Ejecuta `fn` dentro de una transacción; hace ROLLBACK si lanza un error. */
  tx<T>(fn: (q: Queryable) => Promise<T>): Promise<T>;
  /** Ejecuta SQL con varias sentencias y sin parámetros (migraciones). */
  exec(sql: string): Promise<void>;
  close(): Promise<void>;
  readonly kind: "postgres" | "pglite";
}

class PostgresDb implements Db {
  readonly kind = "postgres" as const;
  constructor(private readonly pool: pg.Pool) {}

  async query<T>(sql: string, params: unknown[] = []): Promise<T[]> {
    const res = await this.pool.query(sql, params);
    return res.rows as T[];
  }

  async tx<T>(fn: (q: Queryable) => Promise<T>): Promise<T> {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const result = await fn({
        query: async <R>(sql: string, params: unknown[] = []) => (await client.query(sql, params)).rows as R[],
      });
      await client.query("COMMIT");
      return result;
    } catch (err) {
      await client.query("ROLLBACK");
      throw err;
    } finally {
      client.release();
    }
  }

  async exec(sql: string): Promise<void> {
    await this.pool.query(sql);
  }

  async close(): Promise<void> {
    await this.pool.end();
  }
}

class PgliteDb implements Db {
  readonly kind = "pglite" as const;
  constructor(private readonly pg: PGlite) {}

  async query<T>(sql: string, params: unknown[] = []): Promise<T[]> {
    const res = await this.pg.query<T>(sql, params);
    return res.rows;
  }

  async tx<T>(fn: (q: Queryable) => Promise<T>): Promise<T> {
    return this.pg.transaction(async (t) =>
      fn({ query: async <R>(sql: string, params: unknown[] = []) => (await t.query<R>(sql, params)).rows }),
    );
  }

  async exec(sql: string): Promise<void> {
    await this.pg.exec(sql);
  }

  async close(): Promise<void> {
    await this.pg.close();
  }
}

export interface DbOptions {
  databaseUrl?: string;
  /** Carpeta de PGlite. `memory` crea una base en memoria (pruebas). */
  pgliteDir?: string;
}

export async function createDb(opts: DbOptions): Promise<Db> {
  if (opts.databaseUrl) {
    // int8 (COUNT, SUM) llega como string en `pg`; las consultas hacen cast explícito a int/float8.
    const pool = new pg.Pool({ connectionString: opts.databaseUrl, max: 10 });
    return new PostgresDb(pool);
  }
  const dir = opts.pgliteDir ?? "memory";
  if (dir === "memory") return new PgliteDb(new PGlite());
  mkdirSync(dir, { recursive: true });
  return new PgliteDb(new PGlite(dir));
}
