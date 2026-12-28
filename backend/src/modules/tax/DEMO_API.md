# Tax demo API

These routes are a sandbox for validating the arithmetic engine and parameter workflow. They are not tax advice or a filing calculation.

Enable them only with `TAX_DEMO_ENABLED=true`, a non-production `NODE_ENV`, and `DATABASE_URL` targeting the local `taxbook_sales_test` PostgreSQL database. The normal tax routes remain unchanged and continue to expose only approved configuration.

- `GET /tax/demo/params` lists draft parameter sets; ADMIN only.
- `POST /tax/demo/params` creates a `DRAFT_UNVERIFIED` version; ADMIN only. Approval fields are not accepted by the request schema, and the service always stores `approved_by = NULL`.
- `POST /tax/demo/calculate` runs the arithmetic engine in DEMO mode. Inputs and rounding are explicit demo assumptions.
- `POST /tax/demo/confirm-preview` returns `DRAFT_PREVIEW`; it never persists a period or marks a result confirmed.
- `POST /tax/demo/periods/{period_id}/snapshot` persists the current Ledger inputs and tax parameter fingerprint as an internal draft snapshot.
- `POST /tax/demo/confirm` persists one `DEMO_CONFIRMED` record for a household and period. It requires a fresh snapshot and the exact unverified parameter version/fingerprint captured by that snapshot. Replays return the same result; changing the request or trying to confirm the period with different inputs is rejected.
- `GET /tax/demo/periods/{period_id}/return-draft?format=pdf|xlsx|csv` downloads a synthetic return draft from that household's persisted demo confirmation. All formats carry `BẢN NHÁP / DRAFT`, include source/version and available per-sector values, and are ADMIN-only. CSV uses UTF-8 BOM and neutralizes formula-like values. Form selection reads `tax/tax-params.v1.json` schema v2 / `2026.2-draft`; for historical calculations and `tax/tax-params.2026.3-draft.json` for the current configuration. Both remain `DRAFT_UNVERIFIED` and sandbox-only.
- `POST /tax/demo/threshold-alerts` reads annual net posted revenue from the household Ledger and stores deduplicated alerts for explicit `threshold_ratios_percent` and optional `bracket_boundaries_vnd`. These are request-supplied draft policy values, not fixed defaults. Threshold alerts close when the current revenue no longer meets their configured level. Optional new-household alerts require an explicit establishment date and grace-day policy. `GET /tax/demo/threshold-alerts` is household-scoped; `delivered` is always false.
- `POST /tax/demo/threshold-alerts/from-ba-config` reads threshold and warning ratios from the BA draft source corresponding to the parameter version and annual net posted revenue from the current household Ledger. Bracket crossings use each inclusive BA upper bound plus one VND. `GET /tax/demo/threshold-alerts/history` returns household-scoped `CREATED`, `REOPENED`, and `CLOSED` transitions. Both endpoints remain demo-only, `official=false`, `delivered=false`.
- `POST /tax/demo/reminders` preserves the existing single-schedule response for clients already using it. `POST /tax/demo/reminders/schedule` stores multiple idempotent previews from an explicit due date, configured lead times, and IANA timezone. `days_before_list` can contain the draft-configured 7/3/1 days; no default is applied. Optional holiday dates and a selected adjustment policy are explicit request inputs. `GET /tax/demo/reminders` lists household schedules and status; `POST /tax/demo/reminders/{reminder_id}/complete` closes one reminder for the same household. No reminder is sent.
- `POST /tax/demo/reminders/from-ba-config` selects B0–B3 from annual net posted Ledger revenue, then reads the monthly, quarterly, annual-notice, annual-settlement, and 7/3/1 reminder rules from that same BA v2 draft file. Weekend handling is automatic per the configured `NEXT_WORKING_DAY` rule; only explicit holiday dates in the request are applied because the BA file does not contain a complete holiday calendar. Confirming a demo tax period automatically completes open reminders with the same household and period label in the same database transaction.
- `POST /tax/demo/threshold-preview` and `POST /tax/demo/reminder-preview` remain stateless arithmetic previews.

The sandbox proposal records are immutable. Once a demo period is confirmed, the local sandbox trigger rejects Ledger inserts, updates, or deletes whose dates fall inside that period. This is a test-only freeze and does not change the official `tax_period` status or represent a legal filing. The corresponding database proposal must only be installed in the disposable local test database.

Current BA decisions are still needed for approved rates, thresholds, sector mapping, filing periods, official rounding, complete holiday calendars, new-household policy, notification policy, and official return templates. No official calculation or notification is enabled. The BA v2 schedule is a draft preview only; no real message delivery is connected. The generated PDF/XLSX and persisted alert/reminder rows are deliberately generic sandbox records, not statutory forms or approved schedules.


## Gate 3 policy 2026.3-draft

Publish `config/tax/fixtures/tax-params.2026.3-draft.fixture.json` through
`POST /admin/tax-param-sets` using an ADMIN sandbox JWT and an `Idempotency-Key`.
The local sandbox selects `2026.3-draft` by default. An explicit
`TAX_DEMO_READ_VERSION` still selects a different version for new periods and
parameter reads. Existing periods and confirmations retain their pinned
parameter and amounts.

The fixture is the normalized form of the unmodified BA JSON at
`tax/tax-params.2026.3-draft.json` from BA commit
`40f3f69d790340057eb4ce8d19f140f237c94db3`. Ratio PIT consumes the yearly
deduction in descending PIT-rate order, then descending sector revenue, then
BA sector order. VAT due uses current-period revenue after the household
crosses the exemption threshold. Household VAT YTD combines prior declared
VAT with current VAT. Sector `vat_period_vnd` is available independently.
Sector `vat_ytd_vnd` is null when the earlier declaration has nonzero VAT
available only at household level.

TV-11 uses explicit `PROPERTY_RENTAL` in the draft engine. The rule covers
pure property rental within the ratio bracket. Generic Ledger `RENTAL_AGENT`
does not identify rental versus agency activity, so the new policy rejects that
ambiguous input with HTTP 422 (VALIDATION_FAILED). BA excludes that Ledger
flow from the agreed demo. TV-11 verifies the explicit property-rental
activity at Tax Engine level. Ledger-to-API TV-11 is outside that evidence.
The three explicit eligible agency activities retain the VAT
override. Mixed property rental, property rental above the ratio bracket, and
filing real tax remain outside Gate 3. The parameter version stays
`DRAFT_UNVERIFIED` and demo output stays `official=false`.

Ledger-backed previews use complete calendar quarters until the quarter that
crosses 50 billion has ended. Subsequent filings that year use whole calendar
months. A 2026.3 annual PIT settlement draft requires the applicable closed
filings, subtracts previously declared PIT and adds no new VAT. The annual
settlement is a draft export over those periods. A finalized sandbox filing
continues to reject recalculation and accepts replay with the original key.
