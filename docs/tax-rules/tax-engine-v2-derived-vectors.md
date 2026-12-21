# Tax Engine v2 vectors — draft evidence

Status: **DEMO / DRAFT_UNVERIFIED**. This file records test inputs and provenance; it
does not approve rates, legal interpretations, ADR-019/020/021, or an official return.

## BA vectors found

The fetched BA branch `origin/ngoc-thai/BA-lead` at `2325b884112a3f4b0ff783eaf54499dfe94662e1`
contains `docs/test-plan/tax-test-vectors.csv`, dated under tax rules v1.1 draft.
The six source vectors are exercised unchanged by `tax-engine-v2.test.ts`:

| ID | Industry | Annual revenue | Expense | VAT | PIT ratio method | PIT income method |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| TV-01 | GOODS_DISTRIBUTION | 2,400,000,000 | 2,200,000,000 | 24,000,000 | 7,000,000 | 30,000,000 |
| TV-02 | PRODUCTION_TRANSPORT | 1,800,000,000 | 1,500,000,000 | 54,000,000 | 12,000,000 | 45,000,000 |
| TV-03 | SERVICE | 1,200,000,000 | 900,000,000 | 60,000,000 | 4,000,000 | 45,000,000 |
| TV-04 | SERVICE | 1,000,000,000 | 0 | 0 | 0 | 0 |
| TV-05 | SERVICE | 1,000,000,001 | 900,000,000 | 50,000,000 | 0 | 15,000,000 |
| TV-06 | GOODS_DISTRIBUTION | 4,000,000,000 | 3,500,000,000 | 40,000,000 | not supplied | 85,000,000 |

These expected values come from the BA CSV, not a verified lecturer/legal answer key.
TV-05 integer VND results use the fixture's draft `HALF_UP` rule.

## Derived vectors

No TV-07 through TV-17 source vectors were found on fetched refs. The following cases
are labelled derived and use the assumptions in
[`tax-params.2026.2-draft.fixture.json`](../../config/tax/fixtures/tax-params.2026.2-draft.fixture.json):

| ID | Derived behavior | Draft assumption under test |
| --- | --- | --- |
| DV-07 | Multi-industry exemption allocation | Pro-rata to positive net revenue; allocation must sum to the configured threshold |
| DV-08 | Unassigned revenue | Pro-rata by classified gross revenue |
| DV-09 | Mid-year threshold crossing and declared-tax offset | Recompute cumulative YTD and subtract already declared tax |
| DV-10 | Discount, refund and cancellation | Each reduces YTD revenue; cancellation must reference an original ID and is applied once |
| DV-11 | Expense qualification | Business related, documented, and non-cash at or above configured 5,000,000 VND |
| DV-12 | Negative income-method profit | Report loss, use zero tax base, and carry within activity per draft policy |
| DV-13 | Duplicate reversal, unsafe integer, unspecified VAT | Reject rather than silently accept an invalid amount or assume VAT is zero |
| DV-14 | Missing activity mapping | Reject unallocated revenue when policy selects `REJECT` |
| DV-15 | Multi-activity threshold policy | Reject when policy selects `REJECT_MULTI_ACTIVITY` |
| DV-16 | Unknown VAT for rental-agent activity | Return VAT as unspecified when policy selects `REPORT_UNSPECIFIED` |
| DV-17 | Rounding | Compare exact half-unit under `HALF_UP` and `FLOOR` using integer VND output |
| DV-18 | Bracket boundaries | Test exactly 3B/50B and the next VND, including open-ended B3 |
| DV-19 | Explicit OTHER mapping | Route unallocated revenue/expense to OTHER only when selected by config |

Property checks additionally verify signed allocation conservation and monotonic VAT/
ratio PIT inside B1. All derived vectors run only through the draft engine; none is an
official vector or evidence of an approved tax policy.

| DV-20 | Offline event order | Validate cancellation against its indexed original sale even when reversal arrives first |
