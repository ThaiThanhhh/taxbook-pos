# V6 cross-branch audit — 2026-12-21

Owner: Lê Hoài Bảo (`052205001004`). This is an evidence inventory, not an approval
of tax or report semantics. No other contributor's branch was pushed, rebased, or
merged into `main`.

## Refs inspected

Fetched with `git fetch --all --prune` from `ThaiThanhhh/taxbook-pos`:

| Source | SHA | Evidence inspected |
| --- | --- | --- |
| `main` | `164633beba39c7f7ae0724b3e7e3aed8477f82d8` | `CONTRIBUTING.md`, `README.md`, `api/openapi.yaml`, Ledger/Tax modules and handoff docs |
| `ngoc-thai/BA-lead` | `2325b884112a3f4b0ff783eaf54499dfe94662e1` | `docs/srs/user-stories.md`, `docs/test-plan/uat.md`, `docs/test-plan/tax-test-vectors.csv`, `docs/tax-rules/tax-rules.md`, `config/tax/tax-params.v1-draft.json` |
| `feature/QDung-backend-sales-invoice` | `762b6043c998d9d078370cfe25d51ca2d54aaf77` | migrations `001`–`014`, Sales, Catalog, Auth, inventory and CI workflows |
| `mai-trinh/reports-daily-profit` | `712a3e11235d316654197e970a323004ce6ee5ad` | Mobile report repository/models; no unique backend diff from `main` |
| `mai-trinh/reports-top-products` | `d39be3fdf328fb12021767988eadc3b2126fc7c2` | Mobile report repository/models; no unique backend diff from `main` |
| `mai-trinh/tax-calculation` | `7b5fb1ef59c131894e5eae59a23292a185ec9564` | Mobile tax engine/repository; no unique backend diff from `main` |
| `integration/mobile` | `19f58ed45094bce4bbb6247654fafd43cc3bc1ef` | Mobile report/tax contract usage |
| `feat/tax-remote-calculate` | `84826072e6c58ad29be705623121c60e5daac00a` | Remote calculate client path |
| `feat/m54-m72-m74-screens` | `a1e9c125aa47526b474d13b63ef6eafff02d23ab` | Mobile tax/report screens |
| `tan-tai/tax-boundary-test` | `ab0efed7e1c250934aafafef2c254b6b37c99512` | Draft tax boundary vectors |
| `tan-tai/doi-chieu-hang-so` | `416419035b7539e3a55905f6a12cec752093fa7f` | CSV reconciliation evidence |
| `hoai-bao/ledger-qa-reconciliation` | `4e38b0a74f5baef5f7f96c545bb2254013d0b9f9` | QA tests and handoff |
| `hoai-bao/ledger-benchmark` | `2edc55444370efe8ebc809e0663e2e2e7c39954c` | CSV/scale benchmark report |
| `hoai-bao/backend-dev-security` | `66a57e7653d97427b1b2eb0dc4602c4e6a9d619f` | Same-major dependency patches and audit report |

## What can be concluded from source

- `backend/API_HANDOFF.md` lists the live backend routes. Backend does not currently
  serve Reports, tax calculate/confirm/return-draft, tax parameter admin, threshold
  alerts, or reminders.
- Mobile expects daily-profit fields `date`, `revenue_vnd`, `expense_vnd`,
  `profit_vnd`, and top-products fields `product_id`, `name`, `qty`, `revenue_vnd`.
  It does not define the accounting treatment for refunds, discounts, reversals or
  timezone boundaries. Ledger summary explicitly says its posted amounts are not
  accounting profit or payment cashflow.
- Dũng's latest fetched branch provides Sales, sale items, payments and Catalog
  schemas, but has no return/refund mapping in the inspected migrations. Ranking,
  discount allocation and canceled/refunded sale treatment still need an accepted
  contract. The branch at `762b604` has substantial content beyond the old merged
  PR #5 head `f09690d`; those later commits are not in `main` and were not pushed or
  merged by this audit.
- `tax-params.v0.json` and BA `tax-params.v1-draft.json` are explicitly draft. The
  BA tax rules document lists missing primary legal sources and unresolved questions.
  Draft test vectors are useful synthetic cases; they are not a legal approval or a
  production oracle. The parameter lifecycle also needs an Admin/Auth role contract
  and an assigned migration number from Dũng.
- `GET /reports/cashflow` appears in OpenAPI but no Mobile repository call was found;
  payment receipt and expense settlement semantics remain undefined. No tax return
  PDF/XLSX template or approved filing calendar was found in the inspected refs.

## Verification evidence

On the clean integration worktree based at `main` `164633b`, `npm ci`, build and lint
passed. Lint reports the existing unused `deviceId` warning in the Sales-owned test.
With a private UTF-8 PostgreSQL 17 test cluster, backend `npm test` passed: Jest 22
suites, 101 passed and 25 skipped; Ledger/Tax Node tests 40 passed when
`TEST_DATABASE_URL` was provided. Migration rehearsal passed 3/3, including legacy
schema upgrade, replay, checksum mismatch and rollback. Ledger demo passed with CSV
reconciliation, persisted draft snapshot, stale detection and household isolation.

A local no-commit merge of Dũng's fetched branch into the isolated integration
worktree had no conflicts. Build and lint passed. The selected Sales/Inventory/Auth
unit run had 336 passing tests; 15 Inventory cases stopped at the intentional
`127.0.0.1:5432/taxbook_sales_test` safety guard because this machine's port 5432 is
already occupied. No running database was modified. Dũng's branch CI is green at its
HEAD: CI `50472811846`, Backend Sales and Inventory `50472811844`, Backend Ledger and
Tax `50472811840`.

On the fetched `main` dependency lock, production audit reports one moderate nested
`semver` advisory; full audit reports 27 findings (2 low, 22 moderate, 2 high,
1 critical). The separate security branch reports zero production findings and 22
dev/tooling findings (1 high, 18 moderate, 3 low). No forced or major dependency
upgrade was applied during this audit.

## Remaining owners and decisions

| Work | Needed input |
| --- | --- |
| Daily profit / cashflow meaning, date basis, reversals and expense settlement | Ngọc Thái/BA; Dũng for Sales/payment/refund mapping; Mai Trinh for mobile response contract |
| Top products ranking, returns and discount allocation | Ngọc Thái/BA; Dũng for stable sale-item/product/return persistence; Mai Trinh for pagination/UI contract |
| Tax parameter admin lifecycle and migration | Ngọc Thái/BA for BR-04 approval/immutability; Dũng for Admin role and migration sequence |
| Official calculate/confirm | Ngọc Thái/BA must approve legal source, threshold, methods, rates, period, rounding and mixed-sector/refund behavior |
| Return draft, threshold alerts and reminders | Ngọc Thái/BA for approved template, thresholds and calendar; Mai Trinh for delivery/UI contract |
| Mobile retry/pagination/offline bank-match | Gia Bảo/Mai Trinh, tracked in [issue #72](https://github.com/ThaiThanhhh/taxbook-pos/issues/72) |
| Review | Tấn Tài for CI/tests; Dũng for backend integration; Ngọc Thái for OpenAPI/config/tax changes |

No API in this document is claimed implemented or approved. No source owned by Dũng,
Mai Trinh, Gia Bảo or Ngọc Thái was changed.
