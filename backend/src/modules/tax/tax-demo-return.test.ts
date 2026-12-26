import assert from 'node:assert/strict';
import { test } from 'node:test';
import { unzipSync } from 'fflate';
import { buildTaxDemoCsv, buildTaxDemoPdf, buildTaxDemoXlsx, selectDraftForms, taxDraftExportRows, type TaxDemoReturnData } from './tax-demo-return';

const data = (overrides: Partial<TaxDemoReturnData> = {}): TaxDemoReturnData => ({
  household_id: 'house-demo', period_id: 'period-demo', start_date: '2026-10-01', end_date: '2026-12-31',
  revenue_vnd: 1_200_000_000, expense_vnd: 235_000_000, entry_count: 7, parameter_version: '2026.2-draft',
  parameter_id: 'param-demo', snapshot_id: 'snapshot-demo', source_revision: '42', confirmed_at: '2026-12-21T10:00:00Z',
  calculation: {
    bracket_code: 'B1', pit_method: 'INCOME', vat_vnd: 12_000_000, pit_vnd: 1_000_000, total_tax_vnd: 13_000_000,
    revenue_ytd_vnd: 1_200_000_000, previously_declared_vat_vnd: 2_000_000, previously_declared_pit_vnd: 500_000,
    activity_lines: [{ industry_group: 'SERVICE', period_revenue_vnd: 1_200_000_000, revenue_ytd_vnd: 1_200_000_000, eligible_expense_ytd_vnd: 235_000_000, vat_ytd_vnd: 60_000_000, pit_ytd_vnd: 1_000_000 }],
    excluded_expense_ids: [{ id: 'expense-x', reason: 'NOT_DOCUMENTED' }],
  },
  draft_input: {
    pit_method: 'INCOME',
    period_revenue_events: [{ id: 'sale-1', kind: 'SALE', activity_code: 'SERVICE', amount_vnd: 1_200_000_000 }],
    period_expenses: [{ id: 'expense-x', activity_code: 'SERVICE', amount_vnd: 235_000_000, status: 'POSTED' }],
    previously_declared_vat_vnd: 2_000_000, previously_declared_pit_vnd: 500_000,
  },
  ...overrides,
});

test('draft form profiles cover every requested code and label assumptions as unverified', () => {
  const profiles = [selectDraftForms('B0', 'RATIO'), selectDraftForms('B1', 'RATIO'),
    selectDraftForms('B1', 'INCOME'), selectDraftForms('B2', 'INCOME'), selectDraftForms('B3', 'INCOME')].flat();
  const requested = ['01/TKN-CNKD', '01/CNKD', '02/CNKD-TNCN-QTT', '01/BK-STK', 'S1a-HKD',
    'S2a-HKD', 'S2b-HKD', 'S2c-HKD', 'S2d-HKD', 'S2e-HKD'];
  for (const code of requested) assert.ok(profiles.some(profile => profile.code === code), `missing ${code}`);
  assert.ok(profiles.every(profile => profile.verification === 'DRAFT_UNVERIFIED'));
  assert.deepEqual(selectDraftForms('B0', 'NONE').map(form => form.code), ['01/TKN-CNKD', 'S1a-HKD', '01/BK-STK']);
  assert.deepEqual(selectDraftForms('B1', 'RATIO').map(form => form.code), ['01/CNKD', 'S2a-HKD', '01/BK-STK']);
  assert.ok(selectDraftForms('B1', 'INCOME').some(form => form.code === '02/CNKD-TNCN-QTT'));
  assert.ok(!selectDraftForms('B1', 'RATIO').some(form => form.code === '02/CNKD-TNCN-QTT'));
  assert.deepEqual(selectDraftForms('B1', 'INCOME').filter(form => form.kind === 'SUPPORTING_REGISTER').map(form => form.code), ['S2b-HKD', 'S2c-HKD', 'S2d-HKD', 'S2e-HKD']);
  assert.deepEqual(selectDraftForms('B2', 'INCOME').filter(form => form.kind === 'SUPPORTING_REGISTER').map(form => form.code), ['S2b-HKD', 'S2c-HKD', 'S2d-HKD', 'S2e-HKD']);
  assert.deepEqual(selectDraftForms('B3', 'INCOME').filter(form => form.kind === 'SUPPORTING_REGISTER').map(form => form.code), ['S2b-HKD', 'S2c-HKD', 'S2d-HKD', 'S2e-HKD']);
  assert.deepEqual(selectDraftForms('UNKNOWN', 'INCOME').map(form => form.code), ['01/BK-STK']);
});

test('draft export rows include source/version, industry, expense and already-declared totals', () => {
  const rows = taxDraftExportRows(data());
  assert.ok(rows.some(row => row[0] === 'SOURCE' && row[2] === 'Ledger source revision' && row[3] === '42'));
  assert.ok(rows.some(row => row[0] === 'ACTIVITY' && row[1] === 'SERVICE'));
  assert.ok(rows.some(row => row[0] === 'TAX_BY_SECTOR' && row[2] === 'GTGT theo ngành' && row[4] === 60_000_000));
  assert.ok(rows.some(row => row[0] === 'TAX_BY_SECTOR' && row[2] === 'TNCN theo ngành' && row[4] === 1_000_000));
  assert.ok(rows.some(row => row[0] === 'EXPENSE' && row[1] === 'expense-x' && row[2] === 'NOT_DOCUMENTED'));
  assert.ok(rows.some(row => row[0] === 'TAX_SUMMARY' && row[2] === 'GTGT đã khai' && row[4] === 2_000_000));
  assert.ok(rows.some(row => row[0] === 'STATUS' && row[2] === 'Official' && row[3] === 'false'));
});

test('legacy sandbox result does not infer a YTD bracket or tax history from period revenue', () => {
  const legacy = data({ revenue_vnd: 800_000_000, calculation: {
    method: 'RATIO_REVENUE', vat_vnd: 0, pit_vnd: 0,
  }, draft_input: undefined });
  const rows = taxDraftExportRows(legacy);
  assert.deepEqual(rows.filter(row => row[0] === 'FORM').map(row => row[1]), ['01/BK-STK']);
  for (const label of ['Doanh thu lũy kế', 'GTGT đã khai', 'TNCN đã khai']) {
    assert.deepEqual(rows.find(row => row[2] === label)?.slice(3, 5), ['Chưa xác định', '']);
  }
  assert.equal(rows.find(row => row[2] === 'Tổng thuế dự thảo')?.[4], 0);
});

test('CSV is UTF-8 with BOM, preserves Vietnamese and escapes commas, quotes and newlines', () => {
  const output = buildTaxDemoCsv(data({ draft_input: {
    period_expenses: [
      { id: 'chi-1', activity_code: 'dịch vụ, "đủ"\ndòng', amount_vnd: 100 },
      { id: 'formula', activity_code: '=HYPERLINK("https://invalid")', amount_vnd: 50 },
      { id: 'leading-space-formula', activity_code: '  =1+1', amount_vnd: 10 },
    ],
  } }));
  const csv = output.toString('utf8');
  assert.equal(csv.charCodeAt(0), 0xfeff);
  assert.match(csv, /BẢN NHÁP/);
  assert.match(csv, /"dịch vụ, ""đủ""\ndòng — 100 ₫"/);
  assert.match(csv, /'=HYPERLINK/);
  assert.match(csv, /'  =1\+1/);
  assert.match(csv, /1\.200\.000\.000/);
});

test('XLSX and PDF exports include draft warning, Vietnamese font and detail rows', async () => {
  const xlsx = unzipSync(new Uint8Array(buildTaxDemoXlsx(data())));
  const sheet = Buffer.from(xlsx['xl/worksheets/sheet1.xml']).toString('utf8');
  assert.match(sheet, /BẢN NHÁP/);
  assert.match(sheet, /02\/CNKD-TNCN-QTT/);
  assert.match(sheet, /SERVICE/);
  assert.match(sheet, /expense-x/);
  const pdf = await buildTaxDemoPdf(data());
  assert.equal(pdf.subarray(0, 4).toString(), '%PDF');
  assert.match(pdf.toString('latin1'), /FontFile2/);
});

test('empty draft data still exports a clearly labeled document', () => {
  const empty = data({ calculation: { bracket_code: 'B0', pit_method: 'NONE', vat_vnd: null, pit_vnd: 0 }, draft_input: undefined,
    revenue_vnd: 0, expense_vnd: 0, entry_count: 0 });
  const csv = buildTaxDemoCsv(empty).toString('utf8');
  assert.match(csv, /BẢN NHÁP/);
  assert.match(csv, /Chưa xác định/);
  assert.ok(taxDraftExportRows(empty).length >= 10);
});

test('draft export distinguishes missing PIT from an explicit zero VAT', () => {
  const rows = taxDraftExportRows(data({
    calculation: { vat_vnd: 0, pit_vnd: null },
  }));
  assert.equal(rows.find(row => row[2] === 'GTGT dự thảo còn phải nộp')?.[4], 0);
  assert.deepEqual(rows.find(row => row[2] === 'Tổng thuế dự thảo')?.slice(3, 5), ['Chưa xác định', '']);
});

test('large draft exports handle all bounded rows', () => {
  const source = data({ draft_input: {
    period_revenue_events: Array.from({ length: 5000 }, (_, index) => ({ id: `sale-${index}`, kind: 'SALE', amount_vnd: 10 })),
    period_expenses: Array.from({ length: 5000 }, (_, index) => ({ id: `cost-${index}`, status: 'POSTED', amount_vnd: 3 })),
  } });
  const csv = buildTaxDemoCsv(source);
  const xlsx = buildTaxDemoXlsx(source);
  assert.ok(csv.length > 100_000);
  assert.ok(xlsx.length > 20_000);
});

test('tax total refuses unsafe integer VND arithmetic', () => {
  assert.throws(() => taxDraftExportRows(data({ calculation: {
    bracket_code: 'B1', pit_method: 'RATIO', vat_vnd: Number.MAX_SAFE_INTEGER, pit_vnd: 1,
  } })), /safe integer VND/);
});
