# Tax demo API

These routes are a sandbox for validating the arithmetic engine and parameter workflow. They are not tax advice or a filing calculation.

Enable them only with `TAX_DEMO_ENABLED=true`, a non-production `NODE_ENV`, and `DATABASE_URL` targeting the local `taxbook_sales_test` PostgreSQL database. The normal tax routes remain unchanged and continue to expose only approved configuration.

- `GET /tax/demo/params` lists draft parameter sets; ADMIN only.
- `POST /tax/demo/params` creates a `DRAFT_UNVERIFIED` version; ADMIN only. Approval fields are not accepted by the request schema, and the service always stores `approved_by = NULL`.
- `POST /tax/demo/calculate` runs the arithmetic engine in DEMO mode. Inputs and rounding are explicit demo assumptions.
- `POST /tax/demo/confirm-preview` returns `DRAFT_PREVIEW`; it never persists a period or marks a result confirmed.
- `POST /tax/demo/periods/{period_id}/snapshot` persists the current Ledger inputs and tax parameter fingerprint as an internal draft snapshot.
- `POST /tax/demo/confirm` persists one `DEMO_CONFIRMED` record for a household and period. It requires a fresh snapshot and the exact unverified parameter version/fingerprint captured by that snapshot. Replays return the same result; changing the request or trying to confirm the period with different inputs is rejected.
- `GET /tax/demo/periods/{period_id}/return-draft?format=pdf|xlsx|csv` downloads a synthetic return draft from that household's persisted demo confirmation. All formats carry `BẢN NHÁP / DRAFT`, include source/version and available per-sector values, and are ADMIN-only. CSV uses UTF-8 BOM and neutralizes formula-like values. Form selection reads `tax/tax-params.v1.json` schema v2 / `2026.2-draft`; this configuration remains `DRAFT_UNVERIFIED` and is sandbox-only.
- `POST /tax/demo/threshold-alerts` reads annual revenue from the household Ledger and stores deduplicated 80%, 100%, and above-threshold demo alert records using an explicitly supplied threshold fixture. `delivered` is always false.
- `POST /tax/demo/reminders` stores an idempotent preview schedule from an explicitly supplied due date, lead time, and IANA timezone; `GET /tax/demo/reminders` lists the current household's schedules. No reminder is sent.
- `POST /tax/demo/threshold-preview` and `POST /tax/demo/reminder-preview` remain stateless arithmetic previews.

The sandbox proposal records are immutable. Once a demo period is confirmed, the local sandbox trigger rejects Ledger inserts, updates, or deletes whose dates fall inside that period. This is a test-only freeze and does not change the official `tax_period` status or represent a legal filing. The corresponding database proposal must only be installed in the disposable local test database.

Current BA decisions are still needed for approved rates, thresholds, sector mapping, filing periods, official rounding, filing deadlines, notification policy, and official return templates. No official calculation or notification is enabled. The generated PDF/XLSX and persisted alert/reminder rows are deliberately generic sandbox records, not statutory forms or approved schedules.
