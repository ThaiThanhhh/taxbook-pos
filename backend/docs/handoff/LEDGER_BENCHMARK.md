# Ledger benchmark evidence

Run `npm run benchmark:ledger` from `backend` with `TEST_DATABASE_URL` pointing to a
disposable PostgreSQL database whose name contains `test`. The harness refuses
`DATABASE_URL`, creates an isolated rehearsal schema, runs the rehearsal migration
plan, and removes only that schema in `finally`. CI runs it on PostgreSQL 16. The
benchmark is not a production capacity guarantee; record the CI run and host for every
reported measurement.

## CSV ground truth

The deterministic 1,000-row input contains:

- 600 unique exact date-and-amount matches, each with one correct ledger entry.
- 100 lines with the same amount as a ledger entry on a different date.
- 100 lines with a same-date ledger entry but a different amount.
- 100 exact date-and-amount cases with two candidate ledger entries; the correct
  answer is known, but a safe unique-candidate suggestion must abstain.
- 100 statement-only extras and 50 ledger-only missing statements.

The script imports the CSV, reimports identical bytes, attempts a file with one bad
row and verifies that no rows were added. It reads all suggestions through actual
`BankService.list` keyset pages. Precision is correct suggestions divided by all
suggestions. `recall_unique_unambiguous` uses the 600 unique positives;
`recall_including_ambiguous` uses all 700 known positive transaction pairs. It also
reports false suggestions, ambiguous abstentions, page count and import latency.
Neither recall value is claimed as the BA's ≥80% acceptance metric: BA has not defined
that metric's denominator or how ambiguous transactions count. The API reports
`auto_matched: 0`; every suggestion still requires explicit user confirmation, and
the benchmark asserts no rows were confirmed by import.

## Ledger scale

For separate household IDs, the harness seeds 1,000, 10,000 and 100,000 ledger rows
inside the owned schema. It measures p50/p95 of first-page `LedgerService.list`,
`LedgerSummaryService.range`, and `TaxPeriodService.prepareSnapshot`; page size is 50
and each measurement warms up once before 20 samples (snapshot uses 10). It records
`EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)` for the first-page query, including plan node,
execution/planning time and shared blocks. These timings describe one GitHub Actions
PostgreSQL 16 run; compare like-for-like environments before proposing indexes.

Results belong in the PR's CI log, linked here after the first successful run. No
index or schema change is included without query-plan evidence and a separate review.
