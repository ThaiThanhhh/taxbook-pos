-- Proposal owned by Ledger. Do not apply to production until the team assigns a migration number
-- and approves Sales refund IDs, date basis, activity allocation, and payment mapping.
CREATE TABLE IF NOT EXISTS ledger_sale_refund (
  household_id text NOT NULL,
  refund_id text NOT NULL,
  sale_id text NOT NULL,
  entry_date date NOT NULL,
  amount_vnd bigint NOT NULL CHECK (amount_vnd > 0 AND amount_vnd <= 9007199254740991),
  sector_amounts jsonb NOT NULL CHECK (jsonb_typeof(sector_amounts)='array'),
  payments jsonb NOT NULL CHECK (jsonb_typeof(payments)='array'),
  reason text NOT NULL CHECK (length(reason) BETWEEN 1 AND 500),
  fingerprint text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (household_id, refund_id)
);
CREATE INDEX IF NOT EXISTS ledger_sale_refund_sale_idx ON ledger_sale_refund (household_id, sale_id, entry_date, refund_id);
