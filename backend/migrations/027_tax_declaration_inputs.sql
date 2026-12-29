ALTER TABLE expense ADD COLUMN IF NOT EXISTS tax_details jsonb;
ALTER TABLE expense ADD COLUMN IF NOT EXISTS tax_declared_by text;
ALTER TABLE expense ADD COLUMN IF NOT EXISTS tax_declared_at timestamptz;

CREATE TABLE IF NOT EXISTS expense_tax_audit (
  id uuid PRIMARY KEY,
  household_id text NOT NULL,
  expense_id uuid NOT NULL,
  actor_id text NOT NULL,
  details jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (household_id, expense_id) REFERENCES expense(household_id, id)
);

CREATE TABLE IF NOT EXISTS tax_prior_declaration (
  id uuid PRIMARY KEY,
  household_id text NOT NULL,
  start_date date NOT NULL,
  end_date date NOT NULL CHECK (end_date >= start_date),
  filing_period text NOT NULL CHECK (filing_period IN ('MONTH','QUARTER','YEAR')),
  period_label text NOT NULL,
  revenue_by_sector jsonb NOT NULL,
  eligible_expense_vnd bigint NOT NULL CHECK (eligible_expense_vnd BETWEEN 0 AND 9007199254740991),
  vat_declared_vnd bigint NOT NULL CHECK (vat_declared_vnd BETWEEN 0 AND 9007199254740991),
  pit_declared_vnd bigint NOT NULL CHECK (pit_declared_vnd BETWEEN 0 AND 9007199254740991),
  declaration_reference text,
  declaration_image_url text,
  declared_by text NOT NULL,
  actor_role text NOT NULL CHECK (actor_role IN ('OWNER','ACCOUNTANT')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (declaration_reference IS NOT NULL OR declaration_image_url IS NOT NULL),
  UNIQUE (household_id, start_date, end_date)
);

CREATE OR REPLACE FUNCTION guard_imported_tax_period_ledger_write() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP <> 'INSERT' THEN
    IF OLD.type IN ('REVENUE','EXPENSE') AND EXISTS (SELECT 1 FROM tax_prior_declaration d
      WHERE d.household_id=OLD.household_id AND OLD.entry_date BETWEEN d.start_date AND d.end_date)
    THEN RAISE EXCEPTION 'Imported tax period is locked' USING ERRCODE='23514'; END IF;
  END IF;
  IF TG_OP <> 'DELETE' THEN
    IF NEW.type IN ('REVENUE','EXPENSE') AND EXISTS (SELECT 1 FROM tax_prior_declaration d
      WHERE d.household_id=NEW.household_id AND NEW.entry_date BETWEEN d.start_date AND d.end_date)
    THEN RAISE EXCEPTION 'Imported tax period is locked' USING ERRCODE='23514'; END IF;
  END IF;
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS imported_tax_period_ledger_guard ON ledger_entry;
CREATE TRIGGER imported_tax_period_ledger_guard
BEFORE INSERT OR UPDATE OR DELETE ON ledger_entry
FOR EACH ROW EXECUTE FUNCTION guard_imported_tax_period_ledger_write();
