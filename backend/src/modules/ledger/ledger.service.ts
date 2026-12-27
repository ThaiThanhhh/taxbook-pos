import { ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { Database, SqlClient } from '../../common/database';
import { invalid } from '../../common/http';
import { ExpenseConfirmationInput, ExpenseInput, ExpenseTaxDetails, LedgerQuery } from './dto';
import { assertOpen, cursor, date, hash, idempotent, lockHousehold, money, page, uuid } from './helpers';
import type { SalePosting, SaleRefundPosting, SalesLedgerPort } from './sales-ledger.contract';
import { INDUSTRY_GROUPS } from '../tax/tax-parameter-config';
export type { SalePosting } from './sales-ledger.contract';

const ledgerColumns = 'id, book, entry_date::text, type, amount_vnd::float8, ref_type, ref_id, category, note';
const allowedSectors: ReadonlySet<string> = new Set(INDUSTRY_GROUPS);
const salePaymentRefs = "(ref_type='SALE_PAYMENT' OR starts_with(ref_type, 'SALE_PAYMENT:'))";
interface ExpenseRow {
  id: string; date: string; amount_vnd: number; category: string;
  vendor: string | null; image_url: string | null; source: string;
  confirmed: boolean; confirmed_at: Date | null;
  payment_method: ExpenseInput['payment_method'] | null;
  tax_details: ExpenseTaxDetails | null;
  tax_declared_by: string | null;
  tax_declared_at: Date | null;
}

@Injectable()
export class LedgerService implements SalesLedgerPort {
  constructor(private readonly database: Database) {}

  async list(household: string, query: LedgerQuery) {
    if (query.from && query.to && query.from > query.to) invalid('to', 'Must be on or after from');
    const search = query.search?.trim();
    if (search !== undefined && (!search || search.length > 200)) invalid('search', 'Expected 1–200 non-space characters');
    const scope = { household, book: query.book, from: query.from, to: query.to, type: query.type, search };
    const after = cursor(query.cursor, scope);
    const values: unknown[] = [household];
    const clauses = ['household_id=$1'];
    const bind = (value: unknown) => { values.push(value); return `$${values.length}`; };
    if (query.book !== undefined) clauses.push(`book=${bind(query.book)}`);
    if (query.from !== undefined) clauses.push(`entry_date>=${bind(query.from)}::date`);
    if (query.to !== undefined) clauses.push(`entry_date<=${bind(query.to)}::date`);
    if (query.type !== undefined) clauses.push(`type=${bind(query.type)}`);
    if (search !== undefined) {
      const searchParam = bind(search);
      clauses.push(`strpos(lower(concat_ws(' ',type,ref_type,ref_id,category,note)),lower(${searchParam}))>0`);
    }
    if (after) {
      const afterDate = bind(after[0]);
      const afterId = bind(after[1]);
      clauses.push(`(entry_date,id)>(${afterDate}::date,${afterId}::uuid)`);
    }
    const limit = bind(query.limit + 1);
    const result = await this.database.query(`SELECT ${ledgerColumns} FROM ledger_entry
      WHERE ${clauses.join(' AND ')} ORDER BY entry_date,id LIMIT ${limit}`, values);
    return page(result.rows as { id: string; entry_date: string }[], query.limit, 'entry_date', scope);
  }

  async createExpense(household: string, key: string, input: ExpenseInput, actor?: string) {
    date(input.date); money(input.amount_vnd);
    if (!input.category.trim() || input.amount_vnd <= 0) invalid('expense', 'Category and positive amount required');
    const normalized = { ...input, source: input.source ?? 'MANUAL' };
    if (normalized.source !== 'MANUAL' && input.payment_method !== undefined) {
      invalid('payment_method', 'Only a manual expense can record payment');
    }
    if (input.tax_details && normalized.source !== 'MANUAL') invalid('tax_details', 'Provide OCR tax details when confirming the expense');
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      return idempotent(client, household, 'expense:create', key, normalized, async () => {
        await assertOpen(client, household, input.date);
        const id = randomUUID();
        const confirmed = normalized.source === 'MANUAL';
        await client.query(`INSERT INTO expense (id,household_id,date,amount_vnd,category,vendor,image_url,source,confirmed,confirmed_at)
          VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`,
        [id, household, input.date, input.amount_vnd, input.category, input.vendor ?? null, input.image_url ?? null,
          normalized.source, confirmed, confirmed ? new Date() : null]);
        if (confirmed) await this.postExpense(client, household, id, input);
        if (input.payment_method) await this.postExpensePayment(client, household, id, input, input.payment_method);
        if (input.tax_details) await this.saveExpenseTaxDetails(client, household, id, input.tax_details, actor);
        return this.getExpense(client, household, id);
      });
    });
  }

  async confirmExpense(household: string, id: string, key: string, input: ExpenseConfirmationInput = {}, actor?: string) {
    uuid(id, 'expense_id');
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      return idempotent(client, household, 'expense:confirm', key, { id, ...input }, async () => {
        const expense = await this.getExpense(client, household, id);
        if (expense.confirmed && (input.tax_details || input.payment_method)) {
          throw new ConflictException('Expense was already confirmed');
        }
        if (!expense.confirmed) {
          await assertOpen(client, household, expense.date);
          await client.query('UPDATE expense SET confirmed=true,confirmed_at=now() WHERE household_id=$1 AND id=$2', [household, id]);
          await this.postExpense(client, household, id, expense);
          if (input.payment_method) await this.postExpensePayment(client, household, id, expense, input.payment_method);
          if (input.tax_details) await this.saveExpenseTaxDetails(client, household, id, input.tax_details, actor);
        }
        return this.getExpense(client, household, id);
      });
    });
  }

  async updateExpenseTaxDetails(household: string, id: string, key: string, input: ExpenseTaxDetails, actor?: string) {
    uuid(id, 'expense_id');
    if (!Object.keys(input).length) invalid('tax_details', 'Provide at least one supporting field');
    return this.database.transaction(async client => {
      await lockHousehold(client, household);
      return idempotent(client, household, 'expense:tax-details', key, { id, input }, async () => {
        const expense = await this.getExpense(client, household, id);
        if (!expense.confirmed) throw new ConflictException('Confirm the OCR expense before updating its tax details');
        await assertOpen(client, household, expense.date);
        const locked = await client.query(`SELECT 1 FROM tax_demo_confirmation c JOIN tax_period p
          ON p.id=c.period_id AND p.household_id=c.household_id WHERE c.household_id=$1 AND $2::date BETWEEN p.start_date AND p.end_date`,
        [household, expense.date]);
        if (locked.rows.length) throw new ConflictException({ code: 'PERIOD_LOCKED', message: 'Tax period is locked' });
        await this.saveExpenseTaxDetails(client, household, id, { ...expense.tax_details, ...input }, actor);
        await client.query('UPDATE ledger_household_lock SET ledger_revision=ledger_revision+1 WHERE household_id=$1', [household]);
        return this.getExpense(client, household, id);
      });
    });
  }

  private async saveExpenseTaxDetails(client: SqlClient, household: string, id: string, details: ExpenseTaxDetails, actor?: string) {
    if (!actor) invalid('actor', 'A named account is required to declare expense evidence');
    await client.query(`UPDATE expense SET tax_details=$3::jsonb,tax_declared_by=$4,tax_declared_at=now()
      WHERE household_id=$1 AND id=$2`, [household, id, JSON.stringify(details), actor]);
    await client.query(`INSERT INTO expense_tax_audit(id,household_id,expense_id,actor_id,details)
      VALUES ($1,$2,$3,$4,$5::jsonb)`, [randomUUID(), household, id, actor, JSON.stringify(details)]);
  }

  private async postExpensePayment(client: SqlClient, household: string, id: string,
    expense: { date: string; amount_vnd: number; category: string }, method: NonNullable<ExpenseInput['payment_method']>) {
    const book = method === 'CASH' ? 'CASH' : 'BANK';
    await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,category)
      VALUES ($1,$2,$3,$4,$3,$5,'EXPENSE_PAYMENT',$6,$7)`,
    [randomUUID(), household, book, expense.date, -expense.amount_vnd, id, expense.category]);
  }

  private async getExpense(client: SqlClient, household: string, id: string) {
    const result = await client.query<ExpenseRow>(`SELECT e.id,e.date::text,e.amount_vnd::float8,e.category,e.vendor,
      e.image_url,e.source,e.confirmed,e.confirmed_at,e.tax_details,e.tax_declared_by,e.tax_declared_at,
      (SELECT CASE p.type WHEN 'CASH' THEN 'CASH' WHEN 'BANK' THEN 'BANK_TRANSFER' END
       FROM ledger_entry p WHERE p.household_id=e.household_id AND p.ref_type='EXPENSE_PAYMENT' AND p.ref_id=e.id::text
       AND p.type IN ('CASH','BANK')) AS payment_method
      FROM expense e WHERE e.household_id=$1 AND e.id=$2`, [household, id]);
    if (!result.rows.length) throw new NotFoundException('Expense not found');
    const { payment_method, tax_details, tax_declared_by, tax_declared_at, ...row } = result.rows[0];
    return { ...row, confirmed_at: row.confirmed_at ? new Date(row.confirmed_at).toISOString() : null,
      ...(payment_method ? { payment_method } : {}),
      ...(tax_details ? { tax_details, tax_declared_by, tax_declared_at: new Date(tax_declared_at!).toISOString() } : {}),
      ocr_status: row.source === 'OCR' ? 'DRAFT' : 'NONE' };
  }

  private async postExpense(client: SqlClient, household: string, id: string, expense: Record<string, any>) {
    await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,category)
      VALUES ($1,$2,'EXPENSE',$3,'EXPENSE',$4,'EXPENSE',$5,$6)`,
    [randomUUID(), household, expense.date, expense.amount_vnd, id, expense.category]);
  }

  /** Internal integration seam for Sales. Caller must only pass persisted, accepted sales. */
  async recordSale(household: string, input: SalePosting, transaction?: SqlClient) {
    if (typeof household !== 'string' || !household.trim() || household.length > 200) invalid('household', 'Expected household identifier');
    if (!input || typeof input.sale_id !== 'string' || !input.sale_id.trim() || input.sale_id.length > 200) invalid('sale_id', 'Expected sale identifier up to 200 characters');
    if (!Array.isArray(input.payments) || !input.payments.length) invalid('payments', 'At least one payment required');
    date(input.entry_date); money(input.amount_vnd);
    if (!allowedSectors.has(input.sector_code)) {
      invalid('sector_code', 'Valid sector required');
    }
    const sectorAmounts = input.sector_amounts ?? [{ sector_code: input.sector_code, amount_vnd: input.amount_vnd }];
    if (!Array.isArray(sectorAmounts) || sectorAmounts.length < 1 || sectorAmounts.length > allowedSectors.size) invalid('sector_amounts', 'Expected one amount per selected sector');
    const seenSectors = new Set<string>();
    let sectorTotal = 0;
    for (const item of sectorAmounts) {
      if (!item || !allowedSectors.has(item.sector_code) || seenSectors.has(item.sector_code)) {
        invalid('sector_amounts', 'Sector codes must be valid and unique');
      }
      seenSectors.add(item.sector_code);
      money(item.amount_vnd);
      sectorTotal += item.amount_vnd;
      money(sectorTotal);
    }
    if (sectorTotal !== input.amount_vnd) invalid('sector_amounts', 'Sector amounts must equal sale total');
    let total = 0;
    for (const payment of input.payments) {
      if (!payment || typeof payment !== 'object') invalid('payments', 'Invalid payment');
      money(payment.amount_vnd);
      if (!['CASH','QR_TRANSFER','CARD'].includes(payment.method)) invalid('payments', 'Unknown payment method');
      total += payment.amount_vnd;
      money(total);
    }
    if (total !== input.amount_vnd) invalid('payments', 'Payments must equal sale total');
    const work = async (client: SqlClient) => {
      await lockHousehold(client, household);
      // Deterministic fingerprint guards retries without relying on caller-generated UUIDs.
      const prior = await client.query("SELECT note FROM ledger_entry WHERE household_id=$1 AND ref_id=$2 AND (ref_type='SALE' OR ref_type LIKE 'SALE_SECTOR:%')", [household, input.sale_id]);
      const fingerprint = hash(input);
      if (prior.rows.length) {
        if (prior.rows.length !== sectorAmounts.length || prior.rows.some(row => row.note !== fingerprint)) throw new ConflictException('Sale already posted with different data');
        return { duplicate: true };
      }
      await assertOpen(client, household, input.entry_date);
      for (const sector of sectorAmounts) {
        const refType = sectorAmounts.length === 1 ? 'SALE' : `SALE_SECTOR:${sector.sector_code}`;
        await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,category,note)
          VALUES ($1,$2,'REVENUE',$3,'REVENUE',$4,$5,$6,$7,$8)`,
        [randomUUID(), household, input.entry_date, sector.amount_vnd, refType, input.sale_id, sector.sector_code, fingerprint]);
      }
      // Keep the first ref per book compatible with old readers. Additional v2 payments
      // use their position in the accepted projection to satisfy the existing unique key.
      for (const type of ['CASH', 'BANK']) {
        const payments = input.payments.filter(p => (p.method === 'CASH' ? 'CASH' : 'BANK') === type && p.amount_vnd > 0);
        const grouped = payments.reduce((total, payment) => total + payment.amount_vnd, 0);
        const methods = new Set(payments.map(payment => payment.method));
        const projection = input.sector_amounts ? payments : grouped > 0
          ? [{ amount_vnd: grouped, method: methods.size === 1 ? payments[0].method : null }] : [];
        for (const [index, payment] of projection.entries()) {
          const refType = index === 0 ? 'SALE_PAYMENT' : `SALE_PAYMENT:${index + 1}`;
          await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,category)
            VALUES ($1,$2,$3,$4,$3,$5,$6,$7,$8)`, [randomUUID(), household, type, input.entry_date,
            payment.amount_vnd, refType, input.sale_id, payment.method]);
        }
      }
      return { duplicate: false };
    };
    return transaction ? work(transaction) : this.database.transaction(work);
  }

  /** Reversal preserves the original entries; Sales must retry via an outbox on failure. */
  async reverseSale(household: string, saleId: string, reason: string, transaction?: SqlClient) {
    if (typeof household !== 'string' || !household.trim() || household.length > 200) invalid('household', 'Expected household identifier');
    if (typeof saleId !== 'string' || !saleId.trim() || saleId.length > 200) invalid('sale_id', 'Expected sale identifier up to 200 characters');
    if (typeof reason !== 'string' || !reason.trim() || reason.length > 500) invalid('reason', 'Expected 1–500 characters');
    const work = async (client: SqlClient) => {
      await lockHousehold(client, household);
      const original = await client.query(`SELECT ${ledgerColumns} FROM ledger_entry
        WHERE household_id=$1 AND ref_id=$2 AND (ref_type='SALE' OR ref_type LIKE 'SALE_SECTOR:%' OR ${salePaymentRefs}) ORDER BY id`, [household, saleId]);
      if (!original.rows.length) throw new NotFoundException('Posted sale not found');
      const originalIds = original.rows.map(row => String(row.id));
      const previous = await client.query("SELECT id FROM ledger_entry WHERE household_id=$1 AND ref_type='SALE_REVERSAL' AND ref_id=ANY($2::text[]) LIMIT 1", [household, originalIds]);
      if (previous.rows.length) return { duplicate: true };
      const priorRefunds = await client.query('SELECT sector_amounts,payments FROM ledger_sale_refund WHERE household_id=$1 AND sale_id=$2', [household, saleId]);
      const bankRows = original.rows.filter(row => row.type === 'BANK');
      const priorPayments = priorRefunds.rows.flatMap(refund => (typeof refund.payments === 'string'
        ? JSON.parse(refund.payments) : refund.payments) as Array<{ method: string; amount_vnd: number }>);
      const classifiedBank = bankRows.every(row => row.category === 'CARD' || row.category === 'QR_TRANSFER') &&
        ['CARD','QR_TRANSFER'].every(method => priorPayments.filter(payment => payment.method === method)
          .reduce((total, payment) => total + payment.amount_vnd, 0) <= bankRows.filter(row => row.category === method)
          .reduce((total, row) => total + row.amount_vnd, 0));
      const refundedBySector = new Map<string, number>();
      const refundedByPayment = new Map<string, number>();
      for (const refund of priorRefunds.rows) {
        const sectors = typeof refund.sector_amounts === 'string' ? JSON.parse(refund.sector_amounts) : refund.sector_amounts;
        const payments = typeof refund.payments === 'string' ? JSON.parse(refund.payments) : refund.payments;
        for (const line of sectors as Array<{ sector_code: string; amount_vnd: number }>) {
          refundedBySector.set(line.sector_code, (refundedBySector.get(line.sector_code) ?? 0) + line.amount_vnd);
        }
        for (const payment of payments as Array<{ method: string; amount_vnd: number }>) {
          const type = payment.method === 'CASH' || classifiedBank ? payment.method : 'BANK';
          refundedByPayment.set(type, (refundedByPayment.get(type) ?? 0) + payment.amount_vnd);
        }
      }
      let reversedCount = 0;
      for (const row of original.rows) {
        const refunds = row.book === 'REVENUE' ? refundedBySector : refundedByPayment;
        const key = row.book === 'REVENUE' ? row.category ?? '' : row.book === 'BANK' && classifiedBank ? row.category : row.book;
        const outstanding = refunds.get(key) ?? 0;
        const refunded = Math.min(row.amount_vnd, outstanding);
        refunds.set(key, outstanding - refunded);
        const remaining = row.amount_vnd - refunded;
        if (remaining === 0) continue;
        await assertOpen(client, household, row.entry_date);
        await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,category,note)
          VALUES ($1,$2,$3,$4,$5,$6,'SALE_REVERSAL',$7,$8,$9)`,
        [randomUUID(), household, row.book, row.entry_date, row.type, -remaining, row.id, row.type === 'BANK' && !classifiedBank ? null : row.category, reason]);
        reversedCount++;
      }
      if ([...refundedBySector.values(), ...refundedByPayment.values()].some(amount => amount !== 0)) {
        throw new ConflictException('Refund ledger exceeds original sale balance');
      }
      return { duplicate: reversedCount === 0 };
    };
    return transaction ? work(transaction) : this.database.transaction(work);
  }

  /** Append negative revenue/payment rows for an accepted Sales refund without editing the sale. */
  async refundSale(household: string, input: SaleRefundPosting, transaction?: SqlClient) {
    if (typeof household !== 'string' || !household.trim() || household.length > 200) invalid('household', 'Expected household identifier');
    if (!input || typeof input.refund_id !== 'string' || !input.refund_id.trim() || input.refund_id.length > 200) invalid('refund_id', 'Expected refund identifier up to 200 characters');
    if (typeof input.sale_id !== 'string' || !input.sale_id.trim() || input.sale_id.length > 200) invalid('sale_id', 'Expected sale identifier up to 200 characters');
    date(input.entry_date); money(input.amount_vnd);
    if (input.amount_vnd <= 0) invalid('amount_vnd', 'Refund amount must be positive');
    if (typeof input.reason !== 'string' || !input.reason.trim() || input.reason.length > 500) invalid('reason', 'Expected 1–500 characters');
    if (!Array.isArray(input.sector_amounts) || input.sector_amounts.length < 1 || input.sector_amounts.length > allowedSectors.size) invalid('sector_amounts', 'Expected one amount per selected sector');
    const sectorSeen = new Set<string>();
    let sectorTotal = 0;
    for (const line of input.sector_amounts) {
      if (!line || !allowedSectors.has(line.sector_code) || sectorSeen.has(line.sector_code)) invalid('sector_amounts', 'Sector codes must be valid and unique');
      sectorSeen.add(line.sector_code); money(line.amount_vnd);
      if (line.amount_vnd <= 0) invalid('sector_amounts', 'Refund sector amounts must be positive');
      sectorTotal += line.amount_vnd; money(sectorTotal);
    }
    if (sectorTotal !== input.amount_vnd) invalid('sector_amounts', 'Sector refunds must equal refund total');
    if (!Array.isArray(input.payments) || input.payments.length < 1 || input.payments.length > 3) invalid('payments', 'Expected 1–3 refund payment allocations');
    const methodSeen = new Set<string>();
    let paymentTotal = 0;
    for (const payment of input.payments) {
      if (!payment || !['CASH','QR_TRANSFER','CARD'].includes(payment.method) || methodSeen.has(payment.method)) invalid('payments', 'Payment methods must be valid and unique');
      methodSeen.add(payment.method); money(payment.amount_vnd);
      if (payment.amount_vnd <= 0) invalid('payments', 'Refund payment allocations must be positive');
      paymentTotal += payment.amount_vnd; money(paymentTotal);
    }
    if (paymentTotal !== input.amount_vnd) invalid('payments', 'Payment allocations must equal refund total');
    const normalized: SaleRefundPosting = {
      ...input,
      sector_amounts: [...input.sector_amounts].sort((a, b) => a.sector_code.localeCompare(b.sector_code)),
      payments: [...input.payments].sort((a, b) => a.method.localeCompare(b.method)),
    };
    const fingerprint = hash(normalized);
    const work = async (client: SqlClient) => {
      await lockHousehold(client, household);
      const prior = await client.query('SELECT fingerprint FROM ledger_sale_refund WHERE household_id=$1 AND refund_id=$2', [household, input.refund_id]);
      if (prior.rows.length) {
        if (prior.rows[0].fingerprint !== fingerprint) throw new ConflictException('Refund ID reused with different input');
        return { duplicate: true };
      }
      await assertOpen(client, household, input.entry_date);
      const original = await client.query(`SELECT category, SUM(amount_vnd)::text AS amount_vnd
        FROM ledger_entry WHERE household_id=$1 AND ref_id=$2 AND type='REVENUE'
          AND (ref_type='SALE' OR ref_type LIKE 'SALE_SECTOR:%') GROUP BY category`, [household, input.sale_id]);
      if (!original.rows.length) throw new NotFoundException('Posted sale not found');
      const originalIds = await client.query(`SELECT id::text AS id FROM ledger_entry WHERE household_id=$1 AND ref_id=$2
        AND (ref_type='SALE' OR ref_type LIKE 'SALE_SECTOR:%')`, [household, input.sale_id]);
      const cancelled = await client.query(`SELECT 1 FROM ledger_entry WHERE household_id=$1 AND ref_type='SALE_REVERSAL'
        AND ref_id=ANY($2::text[]) LIMIT 1`, [household, originalIds.rows.map(row => row.id)]);
      if (cancelled.rows.length) throw new ConflictException('Cancelled sale cannot be refunded');

      const originalBySector = new Map<string, number>();
      for (const row of original.rows) originalBySector.set(String(row.category), Number(row.amount_vnd));
      const originalTotal = [...originalBySector.values()].reduce((sum, amount) => sum + amount, 0);
      money(originalTotal, 'sale_total_vnd');
      const priorRefunds = await client.query('SELECT sector_amounts,payments FROM ledger_sale_refund WHERE household_id=$1 AND sale_id=$2', [household, input.sale_id]);
      const refundedBySector = new Map<string, number>();
      const refundedByPayment = new Map<string, number>();
      const jsonArray = (value: unknown): Array<Record<string, unknown>> => typeof value === 'string' ? JSON.parse(value) : value as Array<Record<string, unknown>>;
      for (const priorRefund of priorRefunds.rows) {
        for (const line of jsonArray(priorRefund.sector_amounts)) {
          const code = String(line.sector_code); refundedBySector.set(code, (refundedBySector.get(code) ?? 0) + Number(line.amount_vnd));
        }
        for (const payment of jsonArray(priorRefund.payments)) {
          const type = payment.method === 'CASH' ? 'CASH' : 'BANK';
          refundedByPayment.set(type, (refundedByPayment.get(type) ?? 0) + Number(payment.amount_vnd));
        }
      }
      const refundTotal = priorRefunds.rows.reduce((sum, row) => sum + jsonArray(row.sector_amounts).reduce((lineSum, line) => lineSum + Number(line.amount_vnd), 0), 0);
      if (input.amount_vnd > originalTotal - refundTotal) throw new ConflictException('Refund exceeds remaining sale amount');
      for (const line of normalized.sector_amounts) {
        const available = (originalBySector.get(line.sector_code) ?? 0) - (refundedBySector.get(line.sector_code) ?? 0);
        if (line.amount_vnd > available) throw new ConflictException(`Refund exceeds remaining ${line.sector_code} sale amount`);
      }

      const originalPayments = await client.query(`SELECT type, SUM(amount_vnd)::text AS amount_vnd FROM ledger_entry
        WHERE household_id=$1 AND ${salePaymentRefs} AND ref_id=$2 AND type IN ('CASH','BANK') GROUP BY type`, [household, input.sale_id]);
      const paidByType = new Map<string, number>(originalPayments.rows.map(row => [String(row.type), Number(row.amount_vnd)]));
      for (const payment of normalized.payments) {
        const type = payment.method === 'CASH' ? 'CASH' : 'BANK';
        const allocated = normalized.payments.filter(line => (line.method === 'CASH' ? 'CASH' : 'BANK') === type)
          .reduce((sum, line) => sum + line.amount_vnd, 0);
        if (allocated + (refundedByPayment.get(type) ?? 0) > (paidByType.get(type) ?? 0)) {
          throw new ConflictException(`Refund exceeds remaining ${type} payment amount`);
        }
      }

      await client.query(`INSERT INTO ledger_sale_refund
        (household_id,refund_id,sale_id,entry_date,amount_vnd,sector_amounts,payments,reason,fingerprint)
        VALUES ($1,$2,$3,$4,$5,$6::jsonb,$7::jsonb,$8,$9)`,
      [household, input.refund_id, input.sale_id, input.entry_date, input.amount_vnd,
        JSON.stringify(normalized.sector_amounts), JSON.stringify(normalized.payments), input.reason.trim(), fingerprint]);
      for (const line of normalized.sector_amounts) {
        await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,category,note)
          VALUES ($1,$2,'REVENUE',$3,'REVENUE',$4,$5,$6,$7,$8)`,
        [randomUUID(), household, input.entry_date, -line.amount_vnd, `SALE_REFUND_SECTOR:${line.sector_code}`, input.refund_id, line.sector_code, input.reason.trim()]);
      }
      const paymentByType = new Map<string, number>();
      for (const payment of normalized.payments) {
        const type = payment.method === 'CASH' ? 'CASH' : 'BANK';
        paymentByType.set(type, (paymentByType.get(type) ?? 0) + payment.amount_vnd);
      }
      for (const [type, amount] of paymentByType) {
        await client.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,note)
          VALUES ($1,$2,$3,$4,$3,$5,'SALE_REFUND_PAYMENT',$6,$7)`,
        [randomUUID(), household, type, input.entry_date, -amount, input.refund_id, `${input.sale_id}: ${input.reason.trim()}`]);
      }
      return { duplicate: false };
    };
    return transaction ? work(transaction) : this.database.transaction(work);
  }
}
