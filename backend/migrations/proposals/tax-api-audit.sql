-- Proposal only. Obtain a numbered migration slot from Quang Dung before shared deployment.
CREATE UNIQUE INDEX IF NOT EXISTS tax_period_household_id_unique
  ON tax_period(household_id,id);

CREATE TABLE IF NOT EXISTS tax_period_audit (
  id uuid PRIMARY KEY,
  household_id text NOT NULL,
  period_id uuid NOT NULL,
  actor_role text NOT NULL CHECK (actor_role IN ('OWNER','ACCOUNTANT','ADMIN')),
  action text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (household_id,period_id) REFERENCES tax_period(household_id,id) ON DELETE RESTRICT
);
CREATE INDEX IF NOT EXISTS tax_period_audit_page_idx
  ON tax_period_audit(household_id,period_id,created_at,id);

CREATE TABLE IF NOT EXISTS tax_param_audit (
  id uuid PRIMARY KEY,
  param_set_id uuid NOT NULL REFERENCES tax_param_set(id) ON DELETE RESTRICT,
  actor_role text NOT NULL CHECK (actor_role='ADMIN'),
  action text NOT NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS tax_param_audit_page_idx
  ON tax_param_audit(param_set_id,created_at,id);
