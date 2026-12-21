# Tax demo API

These routes are a sandbox for validating the arithmetic engine and parameter workflow. They are not tax advice or a filing calculation.

Enable them only with `TAX_DEMO_ENABLED=true`, a non-production `NODE_ENV`, and `DATABASE_URL` targeting the local `taxbook_sales_test` PostgreSQL database. The normal tax routes remain unchanged and continue to expose only approved configuration.

- `GET /tax/demo/params` lists draft parameter sets; ADMIN only.
- `POST /tax/demo/params` creates a `DRAFT_UNVERIFIED` version; ADMIN only. Approval fields are not accepted by the request schema, and the service always stores `approved_by = NULL`.
- `POST /tax/demo/calculate` runs the arithmetic engine in DEMO mode. Inputs and rounding are explicit demo assumptions.
- `POST /tax/demo/confirm-preview` returns `DRAFT_PREVIEW`; it never persists a period or marks a result confirmed.
- `POST /tax/demo/threshold-preview` compares supplied revenue against supplied 80%/100% demo boundaries; it creates no alert.
- `POST /tax/demo/reminder-preview` compares two supplied calendar dates; it does not schedule or send a reminder.

The local database must first be initialized with the repository's sandbox tax schema. Do not run that schema against production. Current BA decisions are still needed for approved rates, thresholds, sector mapping, filing periods, official rounding, and return templates. PDF/XLSX exports and official confirmation therefore remain unavailable; threshold/reminder previews do not replace approved alert rules or reminder schedules.
