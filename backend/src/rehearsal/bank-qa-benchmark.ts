import 'reflect-metadata';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { parse } from 'csv-parse/sync';
import { Database } from '../common/database';
import { BankService } from '../modules/ledger/bank.service';
import { migrate, migrationPlan } from './migrations';
import { sandbox } from './sandbox';

type Sale = { giao_dich_id: string; ho_id: string; ngay_gio_utc: string; tong_tien: string; phuong_thuc: string };
type Statement = { ho_id: string; ngay_gio_utc: string; so_tien: string; noi_dung: string; giao_dich_id_khop: string };

const dateFormat = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Ho_Chi_Minh',
  year: 'numeric', month: '2-digit', day: '2-digit' });
const accountingDate = (timestamp: string) => dateFormat.format(new Date(timestamp));
const quote = (value: string) => `"${value.replaceAll('"', '""')}"`;

async function main() {
  const directory = process.argv[2];
  if (!directory) throw new Error('Pass the output directory of the QA seed generator');
  const shiftDates = process.argv[3] === '--shift-one-day';
  const [salesFile, bankFile] = await Promise.all(['giao_dich.csv', 'sao_ke.csv'].map(file => readFile(join(directory, file))));
  const sales: Sale[] = parse(salesFile, { bom: true, columns: true });
  const statement: Statement[] = parse(bankFile, { bom: true, columns: true });
  const positives = sales.filter(sale => ['chuyen_khoan', 'the'].includes(sale.phuong_thuc));
  const byId = new Map(positives.map(sale => [sale.giao_dich_id, sale]));
  assert.ok(statement.length > 0 && positives.length > 0);
  const answerIds = new Set<string>();
  const households = new Map<string, Statement[]>();
  const delayed = new Set<Statement>();
  for (const [index, line] of statement.entries()) {
    if (shiftDates && index % 5 === 0) delayed.add(line);
    if (line.giao_dich_id_khop) {
      const sale = byId.get(line.giao_dich_id_khop);
      assert.ok(sale && sale.ho_id === line.ho_id && sale.tong_tien === line.so_tien);
      assert.ok(!answerIds.has(line.giao_dich_id_khop));
      answerIds.add(line.giao_dich_id_khop);
    }
    const rows = households.get(line.ho_id) ?? [];
    rows.push(line);
    households.set(line.ho_id, rows);
  }
  assert.equal(answerIds.size, positives.length, 'QA answer key must cover every bank posting');

  const scope = await sandbox();
  const priorUrl = process.env.DATABASE_URL;
  process.env.DATABASE_URL = scope.connectionString;
  const database = new Database();
  try {
    await migrate(scope.pool, await migrationPlan());
    for (let offset = 0; offset < positives.length; offset += 500) {
      const rows = positives.slice(offset, offset + 500).map(sale => ({ id: sale.giao_dich_id, household: sale.ho_id,
        entry_date: accountingDate(sale.ngay_gio_utc), amount: sale.tong_tien }));
      await database.query(`INSERT INTO ledger_entry (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id)
        SELECT row.id,row.household,'BANK',row.entry_date,'BANK',row.amount,'SALE_PAYMENT',row.id::text
        FROM jsonb_to_recordset($1::jsonb) AS row(id uuid, household text, entry_date date, amount bigint)`, [JSON.stringify(rows)]);
    }
    const bank = new BankService(database);
    let truePositive = 0;
    let falsePositive = 0;
    let manual = 0;
    let autoMatched = 0;
    for (const [household, rows] of households) {
      // Input retains the original description and every row, including noise.
      // The answer column is only used after collecting the actual suggestions.
      const csv = ['txn_date,amount_vnd,description', ...rows.map(line =>
        [accountingDate(delayed.has(line) ? new Date(Date.parse(line.ngay_gio_utc) + 86_400_000).toISOString() : line.ngay_gio_utc), line.so_tien, quote(line.noi_dung)].join(','))].join('\n');
      const imported = await bank.import(household, csv);
      assert.equal(imported.imported, rows.length);
      autoMatched += imported.auto_matched;
      assert.equal((await bank.import(household, csv)).imported, 0);
      const { rows: importedRows } = await database.query<{ id: string; row_number: number }>(
        'SELECT id,row_number FROM bank_statement_line WHERE household_id=$1', [household]);
      const indexById = new Map(importedRows.map(row => [row.id, row.row_number]));
      let cursor: string | undefined;
      do {
        const page = await bank.list(household, { limit: 200, cursor });
        for (const item of page.items as { id: string; suggested_ledger_id?: string | null }[]) {
          const index = indexById.get(item.id);
          assert.notEqual(index, undefined, 'Unexpected row or duplicate page item');
          indexById.delete(item.id);
          if (!item.suggested_ledger_id) manual++;
          else if (item.suggested_ledger_id === rows[index!].giao_dich_id_khop) truePositive++;
          else falsePositive++;
        }
        cursor = page.next_cursor ?? undefined;
      } while (cursor);
      assert.equal(indexById.size, 0);
    }
    assert.equal(truePositive + falsePositive + manual, statement.length);
    const sha256 = (data: Buffer) => createHash('sha256').update(data).digest('hex');
    console.log(JSON.stringify({ households: households.size, sales: sales.length, total_rows: statement.length,
      shifted_one_day: delayed.size, answer_positive: answerIds.size, answer_unmatched: statement.length - answerIds.size,
      true_positive: truePositive, false_positive: falsePositive, manual_rows: manual, auto_confirmed: autoMatched,
      precision: truePositive + falsePositive ? truePositive / (truePositive + falsePositive) : null,
      recall: truePositive / answerIds.size, correct_over_all_rows: truePositive / statement.length,
      sha256: { giao_dich: sha256(salesFile), sao_ke: sha256(bankFile) } }, null, 2));
  } finally {
    await database.onModuleDestroy();
    if (priorUrl === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = priorUrl;
    await scope.close();
  }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
