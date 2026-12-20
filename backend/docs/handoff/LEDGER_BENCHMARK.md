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

## Recorded run

GitHub Actions run [`50690079929`](https://github.com/ThaiThanhhh/taxbook-pos/actions/runs/50690079929)
completed successfully on PostgreSQL 16.16, commit `cf347ad674e2b30271593412ddc1d7be24304b5d`.
The workflow used one shared CI runner; timings are a baseline for comparison, not a
service-level objective or production capacity claim.

| Ledger rows | List p50 / p95 (ms) | Aggregate p50 / p95 (ms) | Snapshot p50 / p95 (ms) | EXPLAIN current page query |
| ---: | ---: | ---: | ---: | --- |
| 1,000 | 1.43 / 2.07 | 0.73 / 0.82 | 3.56 / 4.16 | 0.851 ms; bitmap heap scan and sort; 27 shared hits |
| 10,000 | 6.90 / 7.14 | 3.24 / 3.48 | 6.30 / 6.85 | 6.873 ms; bitmap heap scan and sort; 235 shared hits |
| 100,000 | 35.88 / 37.36 | 19.06 / 20.74 | 23.32 / 24.40 | 39.100 ms; parallel sequential scan and gather merge; 1,769 shared hits |

The CSV run imported 1,000 rows in 364.94 ms and returned 600 suggestions, all correct
(precision 1.0; unique-unambiguous recall 1.0; recall including ambiguous cases
0.8571). There were zero false suggestions, zero automatic matches and zero confirmed
matches after import. A repeated import added zero rows, and a file with an invalid
row was rejected without inserting any rows. The 100 ambiguous rows were abstentions.
This result does not settle the BA's ≥80% acceptance definition.

The plan evidence at 100,000 rows shows the first-page implementation scans and sorts
the household's candidate rows instead of using an index that preserves the requested
date/id ordering. The simplified predicate query showed the same broad plan and nearly
the same execution time (38.478 ms), so removing optional predicates alone is not
supported as an optimization. Consider a household/date/id covering index only in a
separate reviewed change after measuring write cost and confirming the production
query shape. No index or schema change is included here.
