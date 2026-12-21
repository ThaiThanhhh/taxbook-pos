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
- Cashflow treats positive CASH/BANK Ledger entries as inflow, negative CASH/BANK
  reversals as outflow, and posted EXPENSE Ledger entries as paid on their
  entry_date. Expense payment settlement is not represented in the current
  Ledger schema, so this is only a demo assumption.

No OpenAPI contract was changed. Before production use, BA and Mobile must
confirm these meanings, then the reports module needs a reviewed contract and
the demo database gate must be replaced with the approved runtime policy.

Local tests are run with REPORTS_MODE=DEMO and npm run test:reports.
