# Ledger refund adapter proposal

Owner: Lê Hoài Bảo · GitHub: `052205001004`

Status: Ledger-side adapter and fixture contract for review. This is not a Sales API or an approved tax/accounting policy.

## Current Sales contract found

The latest fetched `feature/QDung-backend-sales-invoice` branch defines the Sales lifecycle as accepted sale posting and `POST /sales/{sale_id}/cancel` with `reason` and `Idempotency-Key`. The Ledger port currently receives `SalePosting` and `reverseSale`. There is no Sales refund resource, refund amount, refund item/industry breakdown, refund payout split, or refund ID in the controller/DTO/migrations. The SRS/OpenAPI material inspected documents cancel, but does not give a partial-refund request/response contract.

## Ledger adapter proposal

`SalesLedgerPort.refundSale(household, input, transaction?)` accepts:

```json
{
  "refund_id": "stable-refund-event-id",
  "sale_id": "accepted-sale-id",
  "entry_date": "2026-11-20",
  "amount_vnd": 300000,
  "sector_amounts": [
    { "sector_code": "GOODS_DISTRIBUTION", "amount_vnd": 180000 },
    { "sector_code": "SERVICE", "amount_vnd": 120000 }
  ],
  "payments": [
    { "method": "CASH", "amount_vnd": 100000 },
    { "method": "QR_TRANSFER", "amount_vnd": 200000 }
  ],
  "reason": "Returned items"
}
```

- `refund_id` is the stable idempotency identity. Exact retries return duplicate; reuse with another payload conflicts.
- Sector lines are required and must sum to the refund total. Ledger will not guess which products/industry were returned.
- Payment lines must sum to the refund total and may not exceed remaining amounts by original CASH/BANK payment class. `QR_TRANSFER` and `CARD` currently both map to Ledger `BANK`.
- Each accepted refund appends negative `REVENUE` entries (`SALE_REFUND_SECTOR:<sector>`) and negative CASH/BANK payout entries. Original sale rows remain unchanged. Summary and Reports already net signed Ledger entries; snapshot freshness advances through the Ledger revision trigger.
- `entry_date` is the date Sales says the refund/payment adjustment occurred. This date basis is an integration assumption requiring Dũng/BA confirmation.
- Cancellation after partial refund reverses only the unrefunded remainder. A refund after a full cancellation is rejected.
- Refund in a confirmed tax period is rejected. If Sales supplies an active SQL transaction, refund rows and Sales state can commit or roll back together; without it Sales must use a durable outbox.

## Schema proposal

`migrations/proposals/ledger-partial-refund.sql` adds an append-only refund identity/payload table. `ledger/schema.sql` includes it for isolated fresh-test setup. No numbered production migration was created or run; the team must assign the migration number and review upgrade/rollback behavior after Sales schema ownership is agreed.

## Required from Quang Dũng

1. Accepted refund lifecycle/status and which actor may accept it.
2. Stable `refund_id` and idempotency/retry behavior; whether return/refund events are durable and ordered.
3. Trusted `household_id` and accepted `sale_id` mapping.
4. Original sale item/sector breakdown plus partial return quantity/amount by sector; policy for discounts, fees and unallocated lines.
5. Refund business date/time and timezone source.
6. Actual refund payout allocations by CASH/QR/CARD and policy when payout method differs from collection method.
7. Whether refund can follow sale cancellation, or cancellation must become a terminal full-reversal operation.
8. Shared PostgreSQL transaction client or durable outbox/event schema and retry/dead-letter contract.
9. Sales/Invoice/Inventory side effects, such as sale status, credit note and returned stock; Ledger does not change them.

Until those are confirmed, this adapter only proves Ledger behavior against local fixtures. Do not expose it as a new public Sales route or treat its accounting date/allocation as approved policy.
