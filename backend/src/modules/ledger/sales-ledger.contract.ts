import type { SqlClient } from '../../common/database';

/** Accepted sale projection, not a proposed Sales/Household database schema.
 * household is obtained from trusted Sales ownership, never from mobile input.
 * entry_date is the original business date; amounts are integer VND.
 */
export interface SalePosting {
  sale_id: string; entry_date: string; amount_vnd: number; sector_code: string;
  sector_amounts?: { sector_code: string; amount_vnd: number }[];
  payments: { method: 'CASH' | 'QR_TRANSFER' | 'CARD'; amount_vnd: number }[];
}
export interface SaleRefundPosting {
  /** Stable ID for an accepted Sales refund event; retries must reuse it. */
  refund_id: string;
  sale_id: string;
  /** Date the refund/payment adjustment occurred, supplied by Sales. */
  entry_date: string;
  amount_vnd: number;
  /** Required so Ledger never guesses which tax activity was returned. */
  sector_amounts: { sector_code: string; amount_vnd: number }[];
  /** Must equal amount_vnd; CARD and QR_TRANSFER both reconcile to BANK in Ledger. */
  payments: { method: 'CASH' | 'QR_TRANSFER' | 'CARD'; amount_vnd: number }[];
  reason: string;
}
export interface SalesLedgerPort {
  /** Pass the active Sales transaction to commit/rollback together.
   * Without it, Sales must persist an outbox and retry; not an atomic dual write.
   * Caller must propagate errors and roll back; do not swallow errors then commit.
   */
  recordSale(household: string, input: SalePosting, transaction?: SqlClient): Promise<{ duplicate: boolean }>;
  /** Preserve originals and create reversing entries. Retry is safe. */
  reverseSale(household: string, saleId: string, reason: string, transaction?: SqlClient): Promise<{ duplicate: boolean }>;
  /** Record an accepted full/partial refund as additive negative Ledger entries.
   * Sales supplies stable refund/sale IDs, return date, sector lines and payout allocations.
   * Pass its transaction for atomic dual-write; otherwise Sales must retry from a durable outbox.
   */
  refundSale(household: string, input: SaleRefundPosting, transaction?: SqlClient): Promise<{ duplicate: boolean }>;
}
