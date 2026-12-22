# Báo cáo kiểm thử cuối — Ledger & Tax

Ngày: 2026-12-23  
PR: [#92](https://github.com/ThaiThanhhh/taxbook-pos/pull/92)  
Code HEAD có CI dưới đây: `75386abe2e9754daf438d9e48208f64f2a14d05e`

## GitHub Actions

| Workflow | Run | Kết quả |
|---|---|---|
| [CI / OpenAPI](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183595985) | 51183595985 | SUCCESS |
| [Sales / Inventory](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183595872) | 51183595872 | SUCCESS |
| [Backend Ledger / Tax](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183596030) | 51183596030 | SUCCESS |
| [Mobile Flutter](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51183595982) | 51183595982 | SUCCESS; base 777/777, proposal 782/782; analyze passed |

These initial runs are attached to `75386abe`. After the evidence and handoff commits were pushed, all four workflows also passed on HEAD `a05300726fb6db6bd3392608b462f95e8186ce11`: [CI/OpenAPI 51187104138](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104138), [Sales/Inventory 51187104130](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104130), [Backend Ledger/Tax 51187104288](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104288), [Mobile Flutter 51187104293](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/51187104293). Mobile again passed 777 base and 782 proposal tests. The manual candidate-generation job was skipped by its workflow_dispatch-only condition; the full Flutter base/proposal suites ran. Do not count the conditional candidate job as a skipped test suite. These latest runs are on `a053007`, the current report commit's parent; the next documentation-only commit should receive normal PR CI.

## Backend, database and browser

- `npm ci`: pass; install reports 20 moderate advisories in development/tooling dependencies.
- lint and build: pass in Backend Ledger/Tax workflow.
- Jest ledger: stage 1: 130 passed, 0 failed, 2 skipped; PostgreSQL stage 2: 132 passed, 0 failed, 0 skipped.
- General backend Jest summary: 32 suites passed, 9 skipped; 268 tests passed, 93 skipped of 361. The skipped suites require `DATABASE_URL`; separate workflow with PostgreSQL ran Sales/Inventory 40 suites / 360 tests, all passed, with no pending tests. Do not add these aggregate counts together because suites overlap.
- Reports test: 4 passed, 1 skipped; database-backed Reports demo integration ran in the successful Sales/Inventory workflow.
- Migration rehearsal: 3 passed, 0 failed, 0 skipped.
- `demo:ledger`: two runs against clean isolated schemas; both reported `skipped: 0`.
- Production dependency audit: `npm audit --omit=dev --audit-level=moderate` passed. Dev/tooling moderate findings remain and were not force-upgraded.
- Browser acceptance: PASS 12/12 on isolated PostgreSQL schemas, 17 routes, no unexpected errors/issues. Exact 150.000 VND QR-only sale persisted once; same payload retry was deduplicated; UI, API state and PostgreSQL-backed demo state agreed after reload. Browser run also exercised six sector codes, cash/transfer/split payment, household isolation, locked period rejection, fresh/stale snapshot, tax draft confirm flow, reminders/alerts and PDF/XLSX/CSV downloads.
- Expected HTTP 422 input validation and 409 locked-period responses were part of negative cases and treated as expected; this is not a claim that there were no raw expected error events.

## PostgreSQL benchmark

`benchmark:ledger` used isolated PostgreSQL up to 100,000 ledger entries and captured `EXPLAIN ANALYZE`. Single-runner latency (ms):

| Rows | Ledger list p50/p95 | Aggregation p50/p95 | Snapshot p50/p95 |
|---:|---:|---:|---:|
| 1,000 | 0.99 / 1.09 | 0.51 / 0.59 | 2.37 / 2.54 |
| 10,000 | 4.76 / 5.15 | 2.73 / 3.39 | 4.35 / 4.70 |
| 50,000 | 22.29 / 23.36 | 19.32 / 19.83 | 21.08 / 22.67 |
| 100,000 | 30.26 / 31.62 | 21.14 / 21.55 | 26.44 / 27.16 |

CSV benchmark sizes: 100, 500, 1,000, 5,000 rows. For each size, precision 1.0, recall among unique unambiguous matches 1.0, recall including intentionally ambiguous candidates 0.857142857..., false suggestions 0, and ambiguous abstention 100%. CSV import does not auto-confirm a reconciliation (`auto_matched=0`); ambiguous records require user review. This benchmark does not claim the BA ≥80% metric without the agreed denominator definition.

## Mobile and skip limitations

Flutter CI passed 777 base / 782 proposal tests and analyze. The 21 Auth golden PNGs are proposal baselines pending Mobile owner review. The Android debug APK builds, but the Pixel AVD failed to boot because it needed 7,372.8 MB data partition with only about 7,220.52 MB available. No actual Flutter app-to-Backend/PostgreSQL E2E was run. `mobile/config/env/dev.json` enables fake Auth and fake Sync, and no service listens on port 3000. Browser demo E2E is separate from Mobile E2E.

The 9 backend suites / 93 tests shown as skipped in the embedded test invocation are database-gated, not asserted successful; Sales/Inventory CI separately covers its PostgreSQL suite. Reports showed one skipped test in its default test invocation, while the successful workflow executes the database demo. Remaining skips should be evaluated by owners if they want those suites moved into the common job rather than treated as inapplicable.

## Evidence files

- [Acceptance matrix](FINAL_ACCEPTANCE_LE_HOAI_BAO.md)
- [Mobile QA](FINAL_MOBILE_QA_LE_HOAI_BAO.md)
- [Final handoff](FINAL_HANDOFF_LE_HOAI_BAO.md)
- Screenshots: `backend/demo-web/screenshots/`
