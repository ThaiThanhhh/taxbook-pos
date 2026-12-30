# Reports demo

This module implements the existing OpenAPI paths for daily profit, top
products, and cashflow, but only for local PostgreSQL demo data. Each request
requires an authorized household JWT, REPORTS_MODE=DEMO, a non-production
NODE_ENV, and a direct loopback connection to a database named
taxbook_sales_test. It refuses other database targets.

The current outputs are demonstrations of the Ledger/Sales data model, not an
approved accounting or filing result:

- Daily profit is posted Ledger revenue less posted Ledger expenses, grouped by
  entry_date. It does not claim taxable income or statutory profit.
- Top products use sales.client_created_at as the local sale time in
  Asia/Ho_Chi_Minh. Sale-level discounts are allocated to lines pro rata by
  gross line value; largest remainders receive the remaining VND units, with
  line_no as the deterministic tie-break. Canceled and not-yet-posted sales
  are excluded. BA must approve the date basis, ranking tie-break, and discount
  allocation before this route can be used for real reports.
- Cashflow totals only posted CASH/BANK Ledger movements by entry_date. Positive
  amounts are inflow. Negative amounts, including recorded payouts and payment
  reversals, are outflow. A revenue or expense entry alone does not establish
  settlement. Days with no payment entries are omitted.

The OpenAPI response shape is unchanged. Before production use, BA and Mobile must
confirm these meanings, then the reports module needs a reviewed contract and
the demo database gate must be replaced with the approved runtime policy.

Local tests are run with REPORTS_MODE=DEMO and npm run test:reports.

## Scope against current contracts

The current SRS only states revenue, expense, and period summaries. OpenAPI and
the Mobile Reports repository currently define daily profit, top products, and
cashflow; Mobile builds text/CSV exports for daily profit and top products.
The following behavior is implemented and remains demo-only:

| Requirement | Current coverage | Boundary |
| --- | --- | --- |
| Revenue and expense | Included in `GET /reports/daily-profit` | Posted Ledger entries and reversals, by `entry_date` |
| Daily profit | Implemented | Revenue minus expense; not taxable or statutory profit |
| Top products | Implemented | `SYNCED`/`INVOICED` Sales only; canceled sales excluded; `limit` 1–50 |
| Cashflow | Implemented | Combined posted CASH/BANK inflow and outflow, including payment refunds and reversals |
| Date range | Partial | Top products and cashflow accept `from`/`to`; daily profit accepts one `date` |
| Export | Partial | Mobile formats daily-profit and top-products text/CSV; no server PDF/XLSX route |
| Pagination and filters | Partial | Date filters and top-products limit exist; cursor pagination and category filters do not |
| Industry report | Not in current contract | Catalog has `sector_code`, but no Reports endpoint groups by it |
| Tax preparation summary | Not in current contract | Reports do not emit tax bases or tax amounts |
| Unpaid sales and partial refunds | Cashflow follows payment postings | Sales requires payments to equal the sale total. Ledger refund postings reduce cash or bank separately from the revenue reversal. |

Industry grouping, tax-preparation output, cursor pagination, expense-specific
filters, and broader exports need an OpenAPI contract proposal and Mobile
agreement before implementation. They must not be inferred from the one-line
SRS summary. The current tests cover signed Ledger reversals, canceled Sales,
discount conservation, the Asia/Ho_Chi_Minh date boundary, household isolation,
empty dates, and invalid range/limit input. The real PostgreSQL test is
`npm run test:reports:postgres` and is also run by `backend-sales.yml`.
