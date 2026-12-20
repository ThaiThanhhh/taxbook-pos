# API handoff — Ledger & Tax

This page describes routes implemented by the current backend. It is not a replacement
for `api/openapi.yaml`; changes to that shared contract require Ngọc Thái's review per
`CONTRIBUTING.md`. Tax calculation/confirmation, return-draft downloads and Reports
routes listed in OpenAPI are **not implemented by this backend**.

## Local setup

Use a disposable PostgreSQL 16 database, never a production or shared database. From
the repository root:

```powershell
docker compose up -d postgres
cd backend
npm ci
Copy-Item .env.example .env
# Configure DATABASE_URL for an empty local database and a random JWT_SECRET of at
# least 32 characters. Keep .env out of Git.
npm run db:bootstrap
npm start
```

The API base URL is `http://127.0.0.1:3000/api/v1`. Bootstrap only initializes an
empty local schema. It does not load or approve tax parameters. For tests against a
real PostgreSQL instance, set `TEST_DATABASE_URL` to a separate empty disposable
database and run `npm test`; CI additionally runs migration rehearsal and the demo
against PostgreSQL 16.

There is no `/auth/login` in this backend. Requests require a bearer JWT signed with
HS256, with valid expiry, configured issuer/audience, a `household_id`, and role
`OWNER`, `ACCOUNTANT`, or `ADMIN`. Household scope comes from the verified token; a
request header/body cannot override it. The local `npm run token:demo -- demo-household`
command is for local testing only.

## Implemented routes

| Method and path | Implemented behavior | Important constraints |
| --- | --- | --- |
| `GET /ledger` | Ledger page | Optional `book`, `from`, `to`, `cursor`; `limit` 1–200, default 50. Cursor is tied to household and filters. |
| `POST /expenses` | Create a manual expense or OCR draft | Requires `Idempotency-Key`; amount is positive integer VND. MANUAL posts immediately; OCR waits for confirm. |
| `POST /expenses/{expense_id}/confirm` | Confirm OCR expense and post once | Requires `Idempotency-Key`; household scoped. |
| `POST /bank-statements/import` | Import CSV upload | Multipart field `file`; one file, maximum 1 MiB, maximum 5,000 rows. Import retry of identical content adds no rows. Suggestions are not automatically confirmed. |
| `GET /bank-statements/matches` | Paginated statement lines and unique exact-match suggestions | Optional `status`, `cursor`, `limit`. |
| `POST /bank-statements/{line_id}/match` | Confirm or remove a match | Requires `Idempotency-Key`; body action is `CONFIRM` with `ledger_id`, or `UNMATCH`. |
| `GET /tax/periods` | List periods for the authenticated household | Read-only. No calculate/confirm/lock route exists. |
| `GET /tax/params?as_of=YYYY-MM-DD` | Read an approved parameter set effective on a date | Returns 404 while no approved set is available; does not expose a draft as official. |

Snapshot persistence is currently a backend service/reader capability, not a public
HTTP route. Reports (`daily-profit`, `top-products`, `cashflow`), tax calculate,
confirm and return-draft routes remain contract/implementation gaps. See
`docs/handoff/REQUIREMENTS_STATUS.md` and `docs/handoff/QA_CONTINUATION_2026-12-21.md`.

## Request examples

Set local variables after obtaining a local demo token:

```sh
BASE=http://127.0.0.1:3000/api/v1
TOKEN='local-demo-token'
```

Create a manual expense. Generate a new UUID for each distinct user action and reuse
that key if retrying the same action:

```sh
curl -i "$BASE/expenses" \
  -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -H 'Idempotency-Key: 8ad160e4-04f3-44ce-a940-7c0b7ad8af9a' \
  --data '{"date":"2026-10-30","amount_vnd":125000,"category":"supplies","source":"MANUAL"}'
```

Read a page and use the returned `next_cursor` unchanged for the next request:

```sh
curl -i "$BASE/ledger?from=2026-10-01&to=2026-10-31&limit=50" \
  -H "Authorization: Bearer $TOKEN"
```

Import and review a demo bank statement. The first request only imports and suggests;
it does not confirm a match:

```sh
curl -i "$BASE/bank-statements/import" \
  -H "Authorization: Bearer $TOKEN" \
  -F 'file=@tests/fixtures/demo-bank.csv;type=text/csv'

curl -i "$BASE/bank-statements/matches?status=UNMATCHED&limit=50" \
  -H "Authorization: Bearer $TOKEN"
```

After reviewing a candidate, explicitly confirm it using a fresh key for this action:

```sh
curl -i "$BASE/bank-statements/LINE_UUID/match" \
  -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -H 'Idempotency-Key: 3f96c50e-92b7-4070-9533-b77851e7dcc8' \
  --data '{"action":"CONFIRM","ledger_id":"LEDGER_UUID"}'
```

Read periods and approved tax parameters:

```sh
curl -i "$BASE/tax/periods" -H "Authorization: Bearer $TOKEN"
curl -i "$BASE/tax/params?as_of=2026-10-30" -H "Authorization: Bearer $TOKEN"
```

## Authentication, idempotency and errors

The guard rejects absent/invalid/expired JWTs with `401`, and a token role outside the
allowed set with `403`. The API derives household scope from the token, including for
IDs, cursors and writes. Cross-household resources are not returned as another
household's data.

For idempotent writes, retry with the same key and same payload to receive the
original result. Reusing a key with a different payload returns `409`. A distinct
action needs a distinct key. Missing or malformed keys and invalid data return `422`.
Period locks and conflicting resource state may also return `409`; unknown or
out-of-household resources return `404`. Tax configuration unavailable returns `503`.
CSV upload limits are enforced at the interceptor and parser. The common error shape
is:

```json
{
  "error": {
    "code": "VALIDATION_FAILED",
    "message": "Invalid input",
    "details": [],
    "trace_id": "generated-uuid"
  }
}
```

Server errors return a generic message and log details on the server; clients should
use `trace_id` for support and must not rely on database exception text.

## Verification boundary

The PR #71 backend CI runs build, lint, embedded and real PostgreSQL tests, production
dependency audit, migration rehearsal and Ledger demo. The CSV and scale benchmark is
run and documented separately on PR #73; it is not a step in PR #71's workflow.
`npm audit --omit=dev`
covers production dependencies only; dev/tooling advisory results are tracked
separately in the security handoff. Tax parameters remain gated by BA approval. No
route described as unimplemented above should be used by Mobile or treated as ready
for production integration.
