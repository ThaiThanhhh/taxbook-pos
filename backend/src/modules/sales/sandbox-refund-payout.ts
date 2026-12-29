import { Injectable, ServiceUnavailableException } from '@nestjs/common';

@Injectable()
export class SandboxRefundPayout {
  confirm(refundId: string, receivedAt: Date) {
    if (process.env.SALES_REFUND_MOCK_PAYOUT !== 'CONFIRMED') {
      throw new ServiceUnavailableException({
        code: 'REFUND_PAYOUT_UNCONFIRMED',
        message: 'Sandbox payout not confirmed',
      });
    }
    // Pure sandbox acknowledgement. Never performs an external transfer.
    return { kind: 'SANDBOX' as const, reference: `SANDBOX:${refundId}`, confirmed_at: receivedAt.toISOString() };
  }
}
