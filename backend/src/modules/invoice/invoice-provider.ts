import { ServiceUnavailableException } from '@nestjs/common';

export interface InvoiceIssueRequest {
  /** Stable idempotency key across claims and worker restarts. */
  invoice_id: string;
  sale_id: string;
  amount_vnd: number;
}

export interface IssuedInvoice {
  status: 'ISSUED';
  series: string;
  number: string;
  provider_ref: string;
  issued_at: string;
}

/** Only an idempotent sandbox provider may be registered with this worker. */
export interface SandboxInvoiceProvider {
  issue(input: InvoiceIssueRequest): Promise<IssuedInvoice>;
}

/** The provider explicitly guarantees it did not issue on this call. */
export class InvoiceNotIssuedTransient extends ServiceUnavailableException {}
export class InvoiceNotIssuedPermanent extends Error {}
