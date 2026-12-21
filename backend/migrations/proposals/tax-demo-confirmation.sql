-- Local PostgreSQL sandbox only. This table is not a filing record and does
-- not lock official tax_period or Ledger data.
CREATE TABLE tax_demo_confirmation (
  id uuid PRIMARY KEY,
  household_id text NOT NULL REFERENCES ledger_household_lock(household_id),
  period_id uuid NOT NULL,
  snapshot_id uuid NOT NULL,
  parameter_id uuid NOT NULL REFERENCES tax_param_set(id),
  parameter_version text NOT NULL,
  source_revision bigint NOT NULL CHECK (source_revision >= 0),
  idempotency_key uuid NOT NULL,
  request_fingerprint text NOT NULL,
  response jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (household_id,period_id) REFERENCES tax_period(household_id,id),
  FOREIGN KEY (household_id,snapshot_id) REFERENCES tax_draft_snapshot(household_id,id),
  UNIQUE (household_id, period_id),
  UNIQUE (household_id, idempotency_key)
);

-- A confirmed sandbox period is immutable for Ledger writes in that date range.
-- This proposal is installed only in the disposable local tax sandbox.
CREATE FUNCTION guard_demo_confirmed_period_ledger_write() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE targets text[] := '{}'; target text; entry_day date;
BEGIN
  IF TG_OP <> 'INSERT' THEN targets := array_append(targets, OLD.household_id); END IF;
  IF TG_OP <> 'DELETE' THEN targets := array_append(targets, NEW.household_id); END IF;
  FOR target IN SELECT DISTINCT unnest(targets) ORDER BY 1 LOOP
    INSERT INTO ledger_household_lock (household_id) VALUES (target) ON CONFLICT DO NOTHING;
    PERFORM 1 FROM ledger_household_lock WHERE household_id=target FOR UPDATE;
    IF TG_OP <> 'INSERT' THEN
      IF EXISTS (
        SELECT 1 FROM tax_demo_confirmation c JOIN tax_period p ON p.id=c.period_id AND p.household_id=c.household_id
        WHERE c.household_id=target AND OLD.entry_date BETWEEN p.start_date AND p.end_date
      ) THEN RAISE EXCEPTION 'Demo-confirmed period is locked' USING ERRCODE='23514'; END IF;
    END IF;
    IF TG_OP <> 'DELETE' THEN
      IF EXISTS (
        SELECT 1 FROM tax_demo_confirmation c JOIN tax_period p ON p.id=c.period_id AND p.household_id=c.household_id
        WHERE c.household_id=target AND NEW.entry_date BETWEEN p.start_date AND p.end_date
      ) THEN RAISE EXCEPTION 'Demo-confirmed period is locked' USING ERRCODE='23514'; END IF;
    END IF;
  END LOOP;
  IF TG_OP='DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER demo_confirmed_period_ledger_guard BEFORE INSERT OR UPDATE OR DELETE ON ledger_entry
FOR EACH ROW EXECUTE FUNCTION guard_demo_confirmed_period_ledger_write();

CREATE FUNCTION guard_tax_demo_confirmation_immutable() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Demo confirmation is immutable' USING ERRCODE='23514';
END;
$$;
CREATE TRIGGER tax_demo_confirmation_immutable_guard BEFORE UPDATE OR DELETE ON tax_demo_confirmation
FOR EACH ROW EXECUTE FUNCTION guard_tax_demo_confirmation_immutable();
