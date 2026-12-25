import type { SqlClient } from '../../common/database';
import type { SalePosting } from '../ledger/sales-ledger.contract';

/** Proposed by Sales. Ledger has not implemented or registered this port. */
export interface VersionedSalePosting {
  posting_version: 2;
  sale_id: string;
  entry_date: string;
  total_vnd: number;
  revenue_by_sector: { sector_code: string; amount_vnd: number }[];
  payments: SalePosting['payments'];
}

export interface ProposedSalesLedgerV2Port {
  /** One sale-level operation. The same Sales transaction is mandatory. */
  recordSaleV2(
    householdId: string,
    posting: VersionedSalePosting,
    transaction: SqlClient,
  ): Promise<{ duplicate: boolean }>;
}
