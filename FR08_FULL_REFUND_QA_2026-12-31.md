# FR-08 / Full Refund sandbox — isolated QA

Date: 2026-12-31 (Asia/Ho_Chi_Minh). Source SHA: `1e149e19d2b95f7c3a29588fe9aad29604658b0b` (`origin/main`). Test image built from this checkout: `taxbook-fr08-qa-test:1e149e1`.

## Isolation and setup

Compose project `taxbook-fr08-qa`, PostgreSQL 16 on host loopback port `55436`, dedicated volume `taxbook-fr08-qa_fr08_pgdata`, internal database `taxbook_sales_test`. Dedicated randomly generated DB/JWT secrets; no values recorded. No QA Invoice Worker was started. Phase2 port 55435, Vincent Store port 55434, tunnel, and existing sessions were not used. Migration manifest verified and all 29 steps applied only to the QA database; history count 29.

## Focused integration results

Command scope: `sales-sync.controller.integration.spec.ts`, Jest `--testNamePattern` for eight selected cases. Outcome: **8 passed, 0 failed, 34 skipped by filter**. Expected 500/503 errors in rollback/negative-path cases appeared in test logs; they were assertions, not suite failures.

| Case | Result | Evidence asserted by existing test |
|---|---|---|
| Catalog → Inventory → Sales, concurrent Cancel and retry | PASS | SYNCED sale; stock 100→97→100; one SALE_RETURN; financial/Outbox counts stable on replay; matching cancel key succeeds, changed reason/key conflicts; Ledger originals and reversals net to zero. |
| Full Refund with `returned_items` | PASS | Full 135000 CASH refund; sale REFUNDED; stock 97→100; SALE_RETURN +3; Ledger CASH and REVENUE net zero; Outbox suppressed; same-key replay returns existing refund. |
| Cancel versus Refund race | PASS | Exactly one adjustment commits; competing operation conflicts. |
| Refund transaction rollback | PASS | Simulated Payment/Ledger/Inventory/Outbox/Sales failures leave no partial refund, stock unchanged, then retry path is exercised. |
| Claimed Invoice Worker job | PASS | FR-08 refuses cancellation after invoice claim. |
| Full Refund without returned goods | PASS | Mixed-payment v2 refund reduces financial reports without restocking. |
| `PERIOD_LOCKED` Full Refund | PASS | Officially imported current period refuses refund without partial financial effects. |
| Prior-month Cancel with current month imported | PASS | Date-specific period guard allows eligible prior-month cancellation. |

These are Backend integration tests with the existing JWT test harness, not Android UI E2E or real payout. No full regression was run. The QA project/container/volume and temporary secrets are removed after this report is saved.

## Handoff pause checkpoint — 2026-12-31

Focused Backend QA remains PASS 8/8; do not rerun as part of APK preparation. Per the 2026-12-31 BA scope decision, Full Refund Android UI/API E2E is outside scope and is not an APK blocker; this does not convert the Backend-only result into Android PASS. The serving stack is at `1e149e1`; latest fetched `origin/main` is `c94eb83a0d4b58dfb7c853239c785ffa741a3c61`, with no Backend Sales/Invoice or Mobile source diff.
