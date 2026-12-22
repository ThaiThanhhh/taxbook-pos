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
DECLARE targets text[] := '{}'; target text;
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

CREATE TABLE tax_demo_threshold_alert (
  id uuid PRIMARY KEY,
  household_id text NOT NULL REFERENCES ledger_household_lock(household_id),
  parameter_id uuid NOT NULL REFERENCES tax_param_set(id),
  tax_year integer NOT NULL CHECK (tax_year BETWEEN 2000 AND 2100),
  alert_level text NOT NULL CHECK (alert_level ~ '^(AT_[0-9]{1,4}_PERCENT|ABOVE_100_PERCENT|BRACKET_CHANGED|NEW_HOUSEHOLD)$'),
  revenue_vnd bigint NOT NULL CHECK (revenue_vnd BETWEEN 0 AND 9007199254740991),
  threshold_vnd bigint NOT NULL CHECK (threshold_vnd BETWEEN 1 AND 9007199254740991),
  status text NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','CLOSED')),
  created_at timestamptz NOT NULL DEFAULT now(),
  official boolean NOT NULL DEFAULT false CHECK (official=false),
  delivered boolean NOT NULL DEFAULT false CHECK (delivered=false),
  UNIQUE (household_id,id)
);
CREATE INDEX tax_demo_threshold_alert_household_idx ON tax_demo_threshold_alert(household_id,tax_year,created_at);
CREATE UNIQUE INDEX tax_demo_threshold_alert_dedupe_idx ON tax_demo_threshold_alert(household_id,parameter_id,tax_year,threshold_vnd,alert_level)
  WHERE alert_level <> 'BRACKET_CHANGED';

CREATE TABLE tax_demo_threshold_alert_event (
  id uuid PRIMARY KEY,
  household_id text NOT NULL REFERENCES ledger_household_lock(household_id),
  alert_id uuid NOT NULL,
  action text NOT NULL CHECK (action IN ('CREATED','REOPENED','CLOSED')),
  status text NOT NULL CHECK (status IN ('OPEN','CLOSED')),
  revenue_vnd bigint NOT NULL CHECK (revenue_vnd BETWEEN 0 AND 9007199254740991),
  created_at timestamptz NOT NULL DEFAULT now(),
  official boolean NOT NULL DEFAULT false CHECK (official=false),
  delivered boolean NOT NULL DEFAULT false CHECK (delivered=false),
  FOREIGN KEY (household_id,alert_id) REFERENCES tax_demo_threshold_alert(household_id,id)
);
CREATE INDEX tax_demo_threshold_alert_event_household_idx ON tax_demo_threshold_alert_event(household_id,created_at,id);

CREATE TABLE tax_demo_revenue_observation (
  household_id text NOT NULL REFERENCES ledger_household_lock(household_id),
  parameter_id uuid NOT NULL REFERENCES tax_param_set(id),
  tax_year integer NOT NULL CHECK (tax_year BETWEEN 2000 AND 2100),
  revenue_vnd bigint NOT NULL CHECK (revenue_vnd BETWEEN 0 AND 9007199254740991),
  bracket_index integer NOT NULL CHECK (bracket_index >= -1),
  observed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (household_id,parameter_id,tax_year)
);

CREATE TABLE tax_demo_reminder (
  id uuid PRIMARY KEY,
  household_id text NOT NULL REFERENCES ledger_household_lock(household_id),
  parameter_id uuid NOT NULL REFERENCES tax_param_set(id),
  filing_period text NOT NULL CHECK (filing_period IN ('MONTH','QUARTER','YEAR')),
  period_label text NOT NULL CHECK (length(trim(period_label)) BETWEEN 1 AND 32),
  due_on date NOT NULL,
  remind_on date NOT NULL,
  days_before integer NOT NULL CHECK (days_before BETWEEN 0 AND 90),
  timezone text NOT NULL CHECK (length(timezone) BETWEEN 1 AND 64),
  status text NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','COMPLETED')),
  created_at timestamptz NOT NULL DEFAULT now(),
  official boolean NOT NULL DEFAULT false CHECK (official=false),
  delivered boolean NOT NULL DEFAULT false CHECK (delivered=false),
  UNIQUE (household_id,parameter_id,filing_period,period_label,days_before)
);
CREATE INDEX tax_demo_reminder_household_idx ON tax_demo_reminder(household_id,remind_on,period_label);
