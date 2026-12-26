import type { SalePosting } from '../ledger/sales-ledger.contract';

/** Sales projection translated to Ledger's existing recordSale contract. */
export interface VersionedSalePosting {
  posting_version: 2;
  sale_id: string;
  entry_date: string;
  total_vnd: number;
  revenue_by_sector: { sector_code: string; amount_vnd: number }[];
  payments: SalePosting['payments'];
}

export function toLedgerSectorPosting(prepared: VersionedSalePosting): SalePosting {
  return {
    sale_id: prepared.sale_id,
    entry_date: prepared.entry_date,
    amount_vnd: prepared.total_vnd,
    sector_code: prepared.revenue_by_sector[0].sector_code,
    sector_amounts: prepared.revenue_by_sector,
    payments: prepared.payments,
  };
}
