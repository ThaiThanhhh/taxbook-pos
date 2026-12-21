-- Proposal only. Do not run this on a production or shared database before team review.
-- Existing periods may be assigned once, but their parameter-set version cannot later change.
CREATE OR REPLACE FUNCTION guard_tax_period_parameter_pin() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.param_set_id IS NOT NULL AND OLD.param_set_id IS DISTINCT FROM NEW.param_set_id THEN
    RAISE EXCEPTION 'Tax period parameter version is pinned' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER tax_period_parameter_pin_guard
BEFORE UPDATE OF param_set_id ON tax_period
FOR EACH ROW EXECUTE FUNCTION guard_tax_period_parameter_pin();

CREATE OR REPLACE FUNCTION guard_used_tax_parameter_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM tax_period WHERE param_set_id = OLD.id) THEN
    RAISE EXCEPTION 'Tax parameter version is used by an existing period' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$$;

CREATE TRIGGER tax_parameter_used_period_guard
BEFORE UPDATE ON tax_param_set
FOR EACH ROW EXECUTE FUNCTION guard_used_tax_parameter_mutation();
