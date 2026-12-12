"""
run_migration.py
Run the ALTER TABLE migration through the Supabase Postgres pooler
using pg8000 (pure-Python, handles TLS 1.3 natively).
"""

import ssl
import sys

import pg8000

POOLER = "aws-0-us-west-2.pooler.supabase.com"
PORT   = 5432
USER   = "postgres.gyvrgmpwaebbbcmvvhix"
PASS   = "ynCAJPhtps8-lj2AdK3UAUkWmSkCauix_ozLiwa_0RI"
DB     = "postgres"

DDL = """
ALTER TABLE bookings
  ADD COLUMN IF NOT EXISTS applied_discount_source TEXT,
  ADD COLUMN IF NOT EXISTS applied_promo_code      TEXT;
ALTER TABLE bookings
  DROP COLUMN IF EXISTS promo_code_used;
SELECT column_name, data_type, is_nullable
FROM   information_schema.columns
WHERE  table_name = 'bookings'
  AND  column_name IN ('applied_discount_source', 'applied_promo_code')
ORDER  BY column_name;
"""

def mk_ssl_ctx() -> ssl.SSLContext:
    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode    = ssl.CERT_NONE   # pooler cert is Cloudflare self-signed
    return ctx

def main():
    print(f"[1] Connecting {POOLER}:{PORT}  user={USER}  ssl=TLSv1.3", flush=True)
    ctx = mk_ssl_ctx()

    try:
        conn = pg8000.connect(
            host=POOLER, port=PORT,
            user=USER, password=PASS, database=DB,
            ssl_context=ctx,
            timeout=10,
        )
        print("[2] TCP+TLS connected ✓", flush=True)

        # Pre-migration check
        with conn.cursor() as cur:
            cur.execute(
                "SELECT column_name FROM information_schema.columns "
                "WHERE table_name='bookings' "
                "  AND column_name IN ('applied_discount_source','applied_promo_code') "
                "ORDER BY column_name"
            )
            before = cur.fetchall()
            print("BEFORE:", [r[0] for r in before] if before else "  (not present)", flush=True)

        # Run DDL
        print("[3] Running DDL migration ...", flush=True)
        with conn.cursor() as cur:
            cur.execute(DDL)
            rows = cur.fetchall()
            print(f"[4] DDL complete. {len(rows)} column rows returned:", flush=True)
            for r in rows:
                print(f"     {r[0]:30s}  {r[1]:20s}  nullable={r[2]}", flush=True)

        conn.close()
        print("\n[DONE] ✓", flush=True)

    except Exception as e:
        print(f"[ERROR] {e}", flush=True)
        sys.exit(1)

if __name__ == "__main__":
    main()
