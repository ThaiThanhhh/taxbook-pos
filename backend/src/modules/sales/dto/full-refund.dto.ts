import { isUUID } from 'class-validator';
import { invalid } from '../../../common/http';

export interface FullRefundRequest {
  amount_vnd: number;
  reason: string;
  returned_items: { line_no: number; qty: number }[];
}

export function parseFullRefund(key: string, body: unknown) {
  if (typeof key !== 'string' || !isUUID(key)) invalid('Idempotency-Key', 'Expected a UUID');
  if (!body || typeof body !== 'object' || Array.isArray(body)) invalid('body', 'Expected an object');
  const input = body as Record<string, unknown>;
  if (Object.keys(input).some((field) => !['amount_vnd', 'reason', 'returned_items'].includes(field))) {
    invalid('body', 'Unexpected field; payout confirmation and accounting date are server-controlled');
  }
  const amount = input.amount_vnd;
  const reason = input.reason;
  const items = input.returned_items === undefined ? [] : input.returned_items;
  if (typeof amount !== 'number' || !Number.isSafeInteger(amount) || amount <= 0) invalid('amount_vnd', 'Expected positive integer VND');
  if (typeof reason !== 'string' || !reason.trim() || reason.length > 500) invalid('reason', 'Expected 1–500 characters');
  if (!Array.isArray(items)) invalid('returned_items', 'Expected an array of original sale lines');
  const seen = new Set<number>();
  const returned_items = items.map((item: unknown) => {
    if (!item || typeof item !== 'object' ||
        Object.keys(item).some((field) => field !== 'line_no' && field !== 'qty')) {
      invalid('returned_items', 'Expected original line_no and returned qty');
    }
    const { line_no, qty } = item as { line_no: number; qty: number };
    if (!Number.isSafeInteger(line_no) || line_no <= 0 || seen.has(line_no) ||
        !Number.isSafeInteger(qty) || qty <= 0 || qty > 2147483647) {
      invalid('returned_items', 'Expected unique positive line_no and positive integer qty');
    }
    seen.add(line_no);
    return { line_no, qty };
  }).sort((a, b) => a.line_no - b.line_no);
  const request: FullRefundRequest = { amount_vnd: amount, reason: reason.trim(), returned_items };
  return { key: key.toLowerCase(), request };
}
