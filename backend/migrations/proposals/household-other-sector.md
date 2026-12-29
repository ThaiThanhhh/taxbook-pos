# Household OTHER proposal

`household-other-sector.sql` preserves the SQL originally named
`015_household_other_sector.sql` on the Bao integration branch. The numbered
`015_sales_accounting_config_backfill.sql` remains unchanged. The proposal is
excluded from the CI migration sequence and must not be applied until ADR-021
is approved. If approved, assign a new unused migration number and coordinate
Household validation, Mobile onboarding and any database that ran the original
sandbox proposal. Do not modify the earlier numbered migrations.
