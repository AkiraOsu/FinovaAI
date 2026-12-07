import type { Db } from "../../db/db.js";
import { Errors } from "../../lib/errors.js";

export interface Business {
  id: string;
  name: string;
  category: string | null;
  rfc: string | null;
  verificationStatus: "unverified" | "pending" | "verified";
  createdAt: Date;
}

interface BusinessRow {
  id: string;
  name: string;
  category: string | null;
  rfc: string | null;
  verification_status: Business["verificationStatus"];
  created_at: Date;
}

const toBusiness = (r: BusinessRow): Business => ({
  id: r.id,
  name: r.name,
  category: r.category,
  rfc: r.rfc,
  verificationStatus: r.verification_status,
  createdAt: r.created_at,
});

export class BusinessService {
  constructor(private readonly db: Db) {}

  async findByOwner(userId: string): Promise<Business | null> {
    const [row] = await this.db.query<BusinessRow>("SELECT * FROM businesses WHERE owner_id = $1", [userId]);
    return row ? toBusiness(row) : null;
  }

  /** Devuelve el negocio del usuario o un error que la app usa para enviarlo a la configuración inicial. */
  async requireByOwner(userId: string): Promise<Business> {
    const business = await this.findByOwner(userId);
    if (!business) throw Errors.conflict("BUSINESS_SETUP_REQUIRED", "Configura tu negocio para continuar");
    return business;
  }

  async upsert(userId: string, input: { name: string; category?: string | null; rfc?: string | null }) {
    const [row] = await this.db.query<BusinessRow>(
      `INSERT INTO businesses (owner_id, name, category, rfc) VALUES ($1, $2, $3, $4)
       ON CONFLICT (owner_id) DO UPDATE SET name = EXCLUDED.name, category = EXCLUDED.category, rfc = EXCLUDED.rfc
       RETURNING *`,
      [userId, input.name.trim(), input.category ?? null, input.rfc?.toUpperCase() ?? null],
    );
    return toBusiness(row!);
  }
}
