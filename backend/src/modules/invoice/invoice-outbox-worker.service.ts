import { ConflictException, Inject, Injectable } from '@nestjs/common';
import { InvoiceOutboxRepository } from './invoice-outbox.repository';
import {
  InvoiceNotIssuedPermanent, InvoiceNotIssuedTransient, type IssuedInvoice, type SandboxInvoiceProvider,
} from './invoice-provider';
import { MockInvoiceProvider } from './mock-invoice.provider';

export type InvoiceWorkerResult =
  | { status: 'EMPTY' }
  | {
      status: 'ISSUED' | 'RETRY' | 'FAILED' | 'STALE' | 'RECONCILIATION_REQUIRED';
      invoice_id: string;
    };

@Injectable()
export class InvoiceOutboxWorkerService {
  constructor(
    private readonly outbox: InvoiceOutboxRepository,
    @Inject(MockInvoiceProvider) private readonly provider: SandboxInvoiceProvider,
  ) {}

  async processNext(): Promise<InvoiceWorkerResult> {
    const job = await this.outbox.claimNext();
    if (!job) return { status: 'EMPTY' };

    let issued: IssuedInvoice;
    let timer: ReturnType<typeof setTimeout> | undefined;
    try {
      const amount = Number(job.amount_vnd);
      if (!Number.isSafeInteger(amount) || amount <= 0) {
        throw new InvoiceNotIssuedPermanent('Invalid invoice amount');
      }
      const timeout = new Promise<never>((_, reject) => {
        timer = setTimeout(() => reject(new Error('Provider response timed out')), 15_000);
      });
      issued = await Promise.race([
        this.provider.issue({ invoice_id: job.invoice_id, sale_id: job.sale_id, amount_vnd: amount }),
        timeout,
      ]);
      if (issued?.status !== 'ISSUED' || !this.validText(issued.series, 50) ||
          !this.validText(issued.number, 50) || !this.validText(issued.provider_ref, 500) ||
          typeof issued.issued_at !== 'string' || !Number.isFinite(Date.parse(issued.issued_at))) {
        throw new Error('Invalid issuance acknowledgement');
      }
    } catch (error) {
      // Only explicit evidence of non-issuance permits a new submission.
      const updated = error instanceof InvoiceNotIssuedTransient
        ? await this.outbox.markFailure(job.id, job.attempts, error.message)
        : await this.outbox.markFailure(job.id, job.attempts,
          error instanceof InvoiceNotIssuedPermanent ? 'Provider rejected issuance' : 'Issuance outcome unknown',
          error instanceof InvoiceNotIssuedPermanent ? 'PERMANENT' : 'UNKNOWN');
      const status = updated?.status;
      return {
        status: status === 'RETRY' || status === 'FAILED' || status === 'RECONCILIATION_REQUIRED' ? status : 'STALE',
        invoice_id: job.invoice_id,
      };
    } finally {
      clearTimeout(timer);
    }

    // If PostgreSQL fails now, the lease is recoverable using the same sandbox key.
    try {
      const completed = await this.outbox.completeIssued(job.id, job.attempts, issued);
      return { status: completed ? 'ISSUED' : 'STALE', invoice_id: job.invoice_id };
    } catch (error) {
      if (!(error instanceof ConflictException)) throw error;
      const updated = await this.outbox.markFailure(job.id, job.attempts, 'Conflicting persistence state', 'UNKNOWN');
      return { status: updated ? 'RECONCILIATION_REQUIRED' : 'STALE', invoice_id: job.invoice_id };
    }
  }

  private validText(value: unknown, maxLength: number): value is string {
    return typeof value === 'string' && !!value.trim() && value.length <= maxLength;
  }
}
