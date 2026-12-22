import PDFDocument from 'pdfkit';
import { zipSync, strToU8 } from 'fflate';
import { resolve } from 'node:path';

export interface TaxDemoReturnData {
  household_id: string;
  period_id: string;
  start_date: string;
  end_date: string;
  revenue_vnd: number;
  expense_vnd: number;
  entry_count: number;
  parameter_version: string;
  source_revision: string;
  snapshot_id?: string;
  parameter_id?: string;
  confirmed_at: string;
  calculation: { vat_vnd: number | null; pit_vnd: number; total_tax_vnd?: number | null; [key: string]: unknown };
  draft_input?: {
    pit_method?: string;
    period_revenue_events?: Array<Record<string, unknown>>;
    period_expenses?: Array<Record<string, unknown>>;
    previously_declared_vat_vnd?: number;
    previously_declared_pit_vnd?: number;
  };
}

export interface DraftFormProfile {
  code: string;
  kind: 'TAX_DECLARATION' | 'SUPPORTING_REGISTER';
  reason: string;
  verification: 'DRAFT_UNVERIFIED';
}

const FORM_SOURCE = 'docs/tax-rules/tax-rules.md v1.1 and config/tax/tax-params.v1-draft.json on ngoc-thai/BA-lead; both DRAFT_UNVERIFIED. Declaration-form mappings are derived assumptions.';
const ledgers = ['S2b-HKD', 'S2c-HKD', 'S2d-HKD', 'S2e-HKD'];

export function selectDraftForms(bracket: string, pitMethod: string): DraftFormProfile[] {
  let codes: Array<[string, DraftFormProfile['kind'], string]>;
  if (bracket === 'B0') codes = [
    ['01/TKN-CNKD', 'TAX_DECLARATION', 'Draft candidate for B0; not present in BA form mapping'],
    ['S1a-HKD', 'SUPPORTING_REGISTER', 'BA draft maps <=1 tỷ to S1a-HKD'],
  ];
  else if (bracket === 'B1' && pitMethod === 'RATIO') codes = [
    ['01/CNKD', 'TAX_DECLARATION', 'Draft candidate; exact legal form mapping is not specified by BA'],
    ['01/BK-STK', 'SUPPORTING_REGISTER', 'Draft candidate; exact legal form mapping is not specified by BA'],
    ['S2a-HKD', 'SUPPORTING_REGISTER', 'BA draft maps the ratio method in 1–3 tỷ to S2a-HKD'],
  ];
  else if (bracket === 'B1') codes = [
    ['01/CNKD', 'TAX_DECLARATION', 'Draft candidate; exact legal form mapping is not specified by BA'],
    ['02/CNKD-TNCN-QTT', 'TAX_DECLARATION', 'BA draft says only profit method has annual settlement'],
    ['01/BK-STK', 'SUPPORTING_REGISTER', 'Draft candidate; exact legal form mapping is not specified by BA'],
    ['S2b-HKD', 'SUPPORTING_REGISTER', 'BA draft maps profit method to S2b–S2e'],
    ['S2c-HKD', 'SUPPORTING_REGISTER', 'BA draft maps profit method to S2b–S2e'],
  ];
  else codes = [
    ['01/CNKD', 'TAX_DECLARATION', 'Draft candidate; exact legal form mapping is not specified by BA'],
    ['02/CNKD-TNCN-QTT', 'TAX_DECLARATION', 'BA draft marks annual settlement required above B1'],
    ['01/BK-STK', 'SUPPORTING_REGISTER', 'Draft candidate; exact legal form mapping is not specified by BA'],
    ...ledgers.map(code => [code, 'SUPPORTING_REGISTER', 'BA draft maps >3 tỷ to S2b–S2e'] as [string, DraftFormProfile['kind'], string]),
  ];
  return codes.map(([code, kind, reason]) => ({ code, kind, reason, verification: 'DRAFT_UNVERIFIED' }));
}

type ExportRow = [section: string, code: string, label: string, value: string, amountVnd: number | '', source: string];
const vnd = new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 0 });
const formatVnd = (value: number | null | undefined) => value === null || value === undefined ? 'Chưa xác định' : `${vnd.format(value)} ₫`;

export function taxDraftExportRows(data: TaxDemoReturnData): ExportRow[] {
  const forms = selectDraftForms(String(data.calculation.bracket_code ?? 'UNMAPPED'),
    data.draft_input?.pit_method ?? String(data.calculation.pit_method ?? 'UNSPECIFIED'));
  const out: ExportRow[] = [
    ['STATUS', '', 'Trạng thái hồ sơ', 'BẢN NHÁP / DRAFT — CHƯA XÁC MINH BIỂU MẪU PHÁP LÝ', '', FORM_SOURCE],
    ['STATUS', '', 'Official', 'false', '', 'Chưa có xác nhận nghiệp vụ và biểu mẫu chính thức'],
    ['PERIOD', '', 'Từ ngày', data.start_date, '', 'tax_period'],
    ['PERIOD', '', 'Đến ngày', data.end_date, '', 'tax_period'],
    ['SOURCE', '', 'Household ID', data.household_id, '', 'JWT household scope'],
    ['SOURCE', '', 'Period ID', data.period_id, '', 'tax_period'],
    ['SOURCE', '', 'Snapshot ID', data.snapshot_id ?? '', '', 'tax_draft_snapshot'],
    ['SOURCE', '', 'Ledger source revision', data.source_revision, '', 'tax_draft_snapshot'],
    ['SOURCE', '', 'Parameter ID', data.parameter_id ?? '', '', 'tax_param_set'],
    ['SOURCE', '', 'Parameter version', data.parameter_version, '', 'tax_param_set'],
    ['SUMMARY', '', 'Doanh thu theo snapshot', formatVnd(data.revenue_vnd), data.revenue_vnd, 'POSTED_LEDGER snapshot'],
    ['SUMMARY', '', 'Chi phí theo snapshot', formatVnd(data.expense_vnd), data.expense_vnd, 'POSTED_LEDGER snapshot; not tax-deductibility approval'],
    ['SUMMARY', '', 'Số bút toán', String(data.entry_count), '', 'POSTED_LEDGER snapshot'],
  ];
  for (const form of forms) out.push(['FORM', form.code, form.kind, form.reason, '', FORM_SOURCE]);
  const activityLines = Array.isArray(data.calculation.activity_lines) ? data.calculation.activity_lines as Array<Record<string, unknown>> : [];
  for (const line of activityLines) out.push(['ACTIVITY', String(line.industry_group ?? ''), 'Tổng hợp doanh thu/chi phí theo ngành',
    `Doanh thu kỳ ${formatVnd(Number(line.period_revenue_vnd ?? 0))}; doanh thu lũy kế ${formatVnd(Number(line.revenue_ytd_vnd ?? 0))}; chi phí đủ điều kiện lũy kế ${formatVnd(Number(line.eligible_expense_ytd_vnd ?? 0))}`,
    Number(line.period_revenue_vnd ?? 0), 'Tax Engine draft input; revenue period total checked against snapshot']);
  for (const event of data.draft_input?.period_revenue_events ?? []) out.push(['REVENUE_EVENT', String(event.id ?? ''), String(event.kind ?? ''),
    `${String(event.activity_code ?? 'CHƯA GÁN NGÀNH')} — ${formatVnd(Number(event.amount_vnd ?? 0))}`,
    Number(event.amount_vnd ?? 0), 'Client-supplied demo detail; aggregate period revenue matched to snapshot']);
  const excluded = new Map(activityExcluded(data.calculation));
  for (const expense of data.draft_input?.period_expenses ?? []) {
    const id = String(expense.id ?? '');
    const reason = excluded.get(id) ?? (expense.status === 'CANCELLED' ? 'CANCELLED' : 'Included by configured demo policy');
    out.push(['EXPENSE', id, reason, `${String(expense.activity_code ?? 'CHƯA GÁN NGÀNH')} — ${formatVnd(Number(expense.amount_vnd ?? 0))}`,
      Number(expense.amount_vnd ?? 0), 'Client-supplied demo detail; qualification remains draft policy']);
  }
  const calc = data.calculation;
  out.push(['TAX_SUMMARY', '', 'Doanh thu lũy kế', formatVnd(Number(calc.revenue_ytd_vnd ?? data.revenue_vnd)), Number(calc.revenue_ytd_vnd ?? data.revenue_vnd), 'Tax Engine sandbox']);
  out.push(['TAX_SUMMARY', '', 'GTGT đã khai', formatVnd(Number(calc.previously_declared_vat_vnd ?? data.draft_input?.previously_declared_vat_vnd ?? 0)), Number(calc.previously_declared_vat_vnd ?? data.draft_input?.previously_declared_vat_vnd ?? 0), 'Draft calculation input']);
  out.push(['TAX_SUMMARY', '', 'TNCN đã khai', formatVnd(Number(calc.previously_declared_pit_vnd ?? data.draft_input?.previously_declared_pit_vnd ?? 0)), Number(calc.previously_declared_pit_vnd ?? data.draft_input?.previously_declared_pit_vnd ?? 0), 'Draft calculation input']);
  out.push(['TAX_SUMMARY', '', 'GTGT dự thảo còn phải nộp', formatVnd(data.calculation.vat_vnd), data.calculation.vat_vnd ?? '', 'Not official; may be unspecified']);
  out.push(['TAX_SUMMARY', '', 'TNCN dự thảo còn phải nộp', formatVnd(data.calculation.pit_vnd), data.calculation.pit_vnd, 'Not official']);
  out.push(['TAX_SUMMARY', '', 'Tổng thuế dự thảo', formatVnd(data.calculation.total_tax_vnd ?? (data.calculation.vat_vnd === null ? null : data.calculation.vat_vnd + data.calculation.pit_vnd)),
    data.calculation.total_tax_vnd ?? (data.calculation.vat_vnd === null ? '' : data.calculation.vat_vnd + data.calculation.pit_vnd), 'Not official']);
  out.push(['SOURCE', '', 'Snapshot created revision', data.source_revision, '', `Generated ${data.confirmed_at}`]);
  return out;
}

function activityExcluded(calculation: TaxDemoReturnData['calculation']): Array<[string, string]> {
  if (!Array.isArray(calculation.excluded_expense_ids)) return [];
  return (calculation.excluded_expense_ids as Array<{ id?: string; reason?: string }>).map(item => [item.id ?? '', item.reason ?? 'Excluded']);
}

export function buildTaxDemoCsv(data: TaxDemoReturnData): Buffer {
  const escape = (value: string | number) => {
    let text = String(value);
    if (typeof value === 'string' && /^[=+\-@\t\r]/.test(text)) text = `'${text}`;
    return /[",\r\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
  };
  const all: Array<Array<string | number>> = [['section', 'code', 'label', 'value', 'amount_vnd', 'source'], ...taxDraftExportRows(data)];
  return Buffer.from(`\uFEFF${all.map(row => row.map(escape).join(',')).join('\r\n')}\r\n`, 'utf8');
}

export function buildTaxDemoXlsx(data: TaxDemoReturnData): Buffer {
  const xml = (value: string) => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');
  const cell = (reference: string, value: string | number) => typeof value === 'number'
    ? `<c r="${reference}"><v>${value}</v></c>`
    : `<c r="${reference}" t="inlineStr"><is><t xml:space="preserve">${xml(value)}</t></is></c>`;
  const all: Array<Array<string | number>> = [['Section', 'Code', 'Label', 'Value', 'Amount VND', 'Source'], ...taxDraftExportRows(data)];
  const sheetRows = all.map((row, index) => `<row r="${index + 1}">${row.map((value, col) => cell(`${String.fromCharCode(65 + col)}${index + 1}`, value)).join('')}</row>`).join('');
  const files: Record<string, Uint8Array> = {
    '[Content_Types].xml': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'),
    '_rels/.rels': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'),
    'xl/workbook.xml': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Tax Draft" sheetId="1" r:id="rId1"/></sheets></workbook>'),
    'xl/_rels/workbook.xml.rels': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'),
    'xl/worksheets/sheet1.xml': strToU8(`<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><dimension ref="A1:F${all.length}"/><sheetData>${sheetRows}</sheetData></worksheet>`),
  };
  return Buffer.from(zipSync(files, { level: 6 }));
}

export async function buildTaxDemoPdf(data: TaxDemoReturnData): Promise<Buffer> {
  const document = new PDFDocument({ size: 'A4', margin: 44, info: { Title: 'BẢN NHÁP - DRAFT, not an official tax return', Subject: 'Synthetic tax sandbox output' } });
  document.font(resolve(__dirname, '../../../assets/fonts/BeVietnamPro-Regular.ttf'));
  const chunks: Buffer[] = [];
  const complete = new Promise<Buffer>((resolve, reject) => {
    document.on('data', chunk => chunks.push(Buffer.from(chunk)));
    document.on('end', () => resolve(Buffer.concat(chunks)));
    document.on('error', reject);
  });
  document.fontSize(18).fillColor('#9b1c1c').text('BẢN NHÁP / DRAFT — KHÔNG PHẢI TỜ KHAI CHÍNH THỨC', { align: 'center' });
  document.moveDown().fontSize(10).fillColor('#111111').text(FORM_SOURCE);
  document.moveDown().fontSize(12).text(`Kỳ: ${data.start_date} đến ${data.end_date}`);
  document.text(`Mã hộ: ${data.household_id} | Kỳ: ${data.period_id}`);
  document.text(`Snapshot: ${data.snapshot_id ?? 'N/A'} | Revision Ledger: ${data.source_revision}`);
  document.text(`Phiên bản tham số: ${data.parameter_version} | Parameter ID: ${data.parameter_id ?? 'N/A'}`);
  document.text(`Doanh thu snapshot: ${formatVnd(data.revenue_vnd)} | Chi phí snapshot: ${formatVnd(data.expense_vnd)} | Bút toán: ${data.entry_count}`);
  document.moveDown().fontSize(13).text('Mẫu dự thảo tham khảo');
  for (const form of selectDraftForms(String(data.calculation.bracket_code ?? 'UNMAPPED'), data.draft_input?.pit_method ?? String(data.calculation.pit_method ?? 'UNSPECIFIED')))
    document.fontSize(9).text(`${form.code} — ${form.reason}`);
  document.moveDown().fontSize(13).text('Tổng hợp thuế dự thảo');
  document.fontSize(10).text(`GTGT đã khai: ${formatVnd(Number(data.calculation.previously_declared_vat_vnd ?? 0))}`);
  document.text(`TNCN đã khai: ${formatVnd(Number(data.calculation.previously_declared_pit_vnd ?? 0))}`);
  document.text(`GTGT dự thảo còn phải nộp: ${formatVnd(data.calculation.vat_vnd)}`);
  document.text(`TNCN dự thảo còn phải nộp: ${formatVnd(data.calculation.pit_vnd)}`);
  document.text(`Tổng thuế dự thảo: ${formatVnd(data.calculation.total_tax_vnd ?? (data.calculation.vat_vnd === null ? null : data.calculation.vat_vnd + data.calculation.pit_vnd))}`);
  document.moveDown().fontSize(13).text('Doanh thu theo ngành');
  const activityLines = Array.isArray(data.calculation.activity_lines) ? data.calculation.activity_lines as Array<Record<string, unknown>> : [];
  if (!activityLines.length) document.fontSize(9).text('Không có dữ liệu chi tiết ngành.');
  for (const line of activityLines) document.fontSize(9).text(`${String(line.industry_group)}: doanh thu kỳ ${formatVnd(Number(line.period_revenue_vnd ?? 0))}; doanh thu lũy kế ${formatVnd(Number(line.revenue_ytd_vnd ?? 0))}; chi phí đủ điều kiện lũy kế ${formatVnd(Number(line.eligible_expense_ytd_vnd ?? 0))}`);
  document.moveDown().fontSize(13).text('Bảng kê chi phí kỳ');
  const expenses = data.draft_input?.period_expenses ?? [];
  if (!expenses.length) document.fontSize(9).text('Không có chi phí trong dữ liệu dự thảo.');
  const excluded = new Map(activityExcluded(data.calculation));
  for (const expense of expenses) document.fontSize(8).text(`${String(expense.id)} | ${String(expense.activity_code ?? 'CHƯA GÁN NGÀNH')} | ${formatVnd(Number(expense.amount_vnd ?? 0))} | ${excluded.get(String(expense.id)) ?? String(expense.status ?? 'DRAFT')}`);
  document.moveDown().fontSize(8).fillColor('#555555').text(`Dữ liệu chi tiết do client cung cấp trong sandbox; tổng doanh thu kỳ đã đối chiếu với snapshot. Tạo lúc ${data.confirmed_at}.`);
  document.end();
  return complete;
}
