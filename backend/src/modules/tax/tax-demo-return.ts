import { resolve } from 'node:path';
import PDFDocument from 'pdfkit';
import { zipSync, strToU8 } from 'fflate';
import { HISTORICAL_BA_DRAFT_VERSION, loadBaDraftSource } from './tax-ba-source';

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
  source?: 'POSTED_LEDGER';
  calculation: { vat_vnd: number | null; pit_vnd: number | null; total_tax_vnd?: number | null; [key: string]: unknown };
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
  kind: 'TAX_DECLARATION' | 'SUPPORTING_REGISTER' | 'SUPPORTING_NOTICE';
  reason: string;
  verification: 'DRAFT_UNVERIFIED';
}

interface DraftTaxConfig {
  schema_version: number;
  status: string;
  version: string;
  brackets: Array<{
    id: string;
    filing_form: string;
    settlement_form?: string;
    annual_settlement: boolean | 'ONLY_IF_PROFIT_METHOD';
    pit: string[];
    ledger: string[] | Record<string, string[]>;
  }>;
  returns: Record<string, { used_by?: string[] }>;
}

export function selectDraftForms(bracket: string, pitMethod: string, parameterVersion?: string): DraftFormProfile[] {
  const { config } = loadBaDraftSource<DraftTaxConfig>(parameterVersion);
  return formsForBracket(config, bracket, pitMethod);
}

function formsForBracket(config: DraftTaxConfig, bracket: string, pitMethod: string): DraftFormProfile[] {
  const bracketConfig = config.brackets.find(item => item.id === bracket);
  if (!bracketConfig) return config.returns['01/BK-STK'] ? [{
    code: '01/BK-STK', kind: 'SUPPORTING_NOTICE', reason: `Khung ${bracket} chưa có trong cấu hình BA v2; chỉ đưa thông báo dùng chung ALL.`, verification: 'DRAFT_UNVERIFIED',
  }] : [];
  const normalizedMethod = pitMethod === 'RATIO' || pitMethod === 'RATIO_REVENUE' ? 'RATIO_OVER_THRESHOLD'
    : pitMethod === 'INCOME' ? bracketConfig.pit.find(method => method.startsWith('PROFIT_'))
      : pitMethod;
  const ledgerForms = Array.isArray(bracketConfig.ledger)
    ? bracketConfig.ledger
    : bracketConfig.ledger[normalizedMethod ?? ''] ?? [];
  const isProfitMethod = Boolean(normalizedMethod?.startsWith('PROFIT_'));
  const codes: Array<[string, DraftFormProfile['kind'], string]> = [
    [bracketConfig.filing_form, 'TAX_DECLARATION', `Mẫu khai cấu hình cho ${bracket}; DRAFT_UNVERIFIED.`],
    ...((bracketConfig.annual_settlement === true || (bracketConfig.annual_settlement === 'ONLY_IF_PROFIT_METHOD' && isProfitMethod)) && bracketConfig.settlement_form
      ? [[bracketConfig.settlement_form, 'TAX_DECLARATION', 'Quyết toán theo cấu hình BA v2; DRAFT_UNVERIFIED.'] as [string, DraftFormProfile['kind'], string]] : []),
    ...ledgerForms.map(code => [code, 'SUPPORTING_REGISTER', `Sổ cấu hình cho ${bracket}/${normalizedMethod ?? 'unresolved'}; DRAFT_UNVERIFIED.`] as [string, DraftFormProfile['kind'], string]),
  ];
  for (const [code, definition] of Object.entries(config.returns)) {
    if (definition.used_by?.includes('ALL') && !codes.some(item => item[0] === code)) {
      codes.push([code, 'SUPPORTING_NOTICE', 'Thông báo cấu hình dùng chung cho mọi khung; DRAFT_UNVERIFIED.']);
    }
  }
  return codes.map(([code, kind, reason]) => ({ code, kind, reason, verification: 'DRAFT_UNVERIFIED' }));
}

function selectFormsForData(data: TaxDemoReturnData, config: DraftTaxConfig): DraftFormProfile[] {
  const ytdRevenue = knownAmount(data.calculation.revenue_ytd_vnd);
  const bracket = String(data.calculation.bracket_code ?? config.brackets.find(item => {
    const source = item as DraftTaxConfig['brackets'][number] & { revenue_from_exclusive: number | null; revenue_to_inclusive: number | null };
    return ytdRevenue !== undefined && (source.revenue_from_exclusive === null || ytdRevenue > source.revenue_from_exclusive) &&
      (source.revenue_to_inclusive === null || ytdRevenue <= source.revenue_to_inclusive);
  })?.id ?? 'UNMAPPED');
  const method = data.draft_input?.pit_method ?? String(data.calculation.pit_method ?? data.calculation.method ?? 'UNSPECIFIED');
  const forms = formsForBracket(config, bracket, method);
  return data.calculation.annual_pit_settlement === true
    ? forms.filter(form => form.kind !== 'TAX_DECLARATION' || form.code === '02/CNKD-TNCN-QTT')
    : forms;
}

function sourceForReturn(data: TaxDemoReturnData) {
  const version = data.parameter_version;
  const historicalCalculation = 'parameter_version' in data.calculation && !('vat_period_vnd' in data.calculation);
  return loadBaDraftSource<DraftTaxConfig>(historicalCalculation ? HISTORICAL_BA_DRAFT_VERSION : version);
}

type ExportRow = [section: string, code: string, label: string, value: string, amountVnd: number | '', source: string];
const vnd = new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 0 });
const formatVnd = (value: number | null | undefined) => value === null || value === undefined ? 'Chưa xác định' : `${vnd.format(value)} ₫`;
const knownAmount = (value: unknown) => typeof value === 'number' ? value : undefined;

function draftTaxTotal(calculation: TaxDemoReturnData['calculation']) {
  if (calculation.vat_vnd == null || calculation.pit_vnd == null) return null;
  return calculation.total_tax_vnd ?? safeMoneySum(calculation.vat_vnd, calculation.pit_vnd);
}

export function taxDraftExportRows(data: TaxDemoReturnData): ExportRow[] {
  const { config, source } = sourceForReturn(data);
  const forms = selectFormsForData(data, config);
  const out: ExportRow[] = [
    ['STATUS', '', 'Trạng thái hồ sơ', 'BẢN NHÁP / DRAFT — CHƯA XÁC MINH BIỂU MẪU PHÁP LÝ', '', source],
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
  for (const form of forms) out.push(['FORM', form.code, form.kind, form.reason, '', source]);
  const activityLines = Array.isArray(data.calculation.activity_lines) ? data.calculation.activity_lines as Array<Record<string, unknown>> : [];
  for (const line of activityLines) {
    const revenue = knownAmount(line.period_revenue_vnd);
    const vat = knownAmount('vat_period_vnd' in line ? line.vat_period_vnd : line.vat_ytd_vnd);
    const pit = knownAmount(line.pit_ytd_vnd);
    out.push(['ACTIVITY', String(line.industry_group ?? ''), 'Tổng hợp doanh thu/chi phí theo ngành',
      `Doanh thu kỳ ${formatVnd(revenue)}; doanh thu lũy kế ${formatVnd(knownAmount(line.revenue_ytd_vnd))}; chi phí đủ điều kiện lũy kế ${formatVnd(knownAmount(line.eligible_expense_ytd_vnd))}; GTGT ${formatVnd(vat)}; TNCN ${formatVnd(pit)}`,
      revenue ?? '', 'Tax Engine draft input; revenue period total checked against snapshot']);
    out.push(['TAX_BY_SECTOR', String(line.industry_group ?? ''), 'GTGT theo ngành', formatVnd(vat), vat ?? '', 'Tax Engine sandbox; DRAFT_UNVERIFIED']);
    out.push(['TAX_BY_SECTOR', String(line.industry_group ?? ''), 'TNCN theo ngành', formatVnd(pit), pit ?? '', 'Tax Engine sandbox; DRAFT_UNVERIFIED']);
  }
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
  const ytd = knownAmount(calc.revenue_ytd_vnd);
  const declaredVat = knownAmount(calc.previously_declared_vat_vnd ?? data.draft_input?.previously_declared_vat_vnd);
  const declaredPit = knownAmount(calc.previously_declared_pit_vnd ?? data.draft_input?.previously_declared_pit_vnd);
  out.push(['TAX_SUMMARY', '', 'Doanh thu lũy kế', formatVnd(ytd), ytd ?? '', 'Tax Engine sandbox']);
  if ('vat_period_vnd' in calc) {
    const periodVat = knownAmount(calc.vat_period_vnd);
    const ytdVat = knownAmount(calc.vat_ytd_vnd);
    out.push(['TAX_SUMMARY', '', 'GTGT kỳ này', formatVnd(periodVat), periodVat ?? '', 'Tax Engine sandbox']);
    out.push(['TAX_SUMMARY', '', 'GTGT lũy kế', formatVnd(ytdVat), ytdVat ?? '', 'Tax Engine sandbox']);
  }
  out.push(['TAX_SUMMARY', '', 'GTGT đã khai', formatVnd(declaredVat), declaredVat ?? '', 'Draft calculation input']);
  out.push(['TAX_SUMMARY', '', 'TNCN đã khai', formatVnd(declaredPit), declaredPit ?? '', 'Draft calculation input']);
  out.push(['TAX_SUMMARY', '', 'GTGT dự thảo còn phải nộp', formatVnd(data.calculation.vat_vnd), data.calculation.vat_vnd ?? '', 'Not official; may be unspecified']);
  out.push(['TAX_SUMMARY', '', 'TNCN dự thảo còn phải nộp', formatVnd(calc.pit_vnd), calc.pit_vnd ?? '', 'Not official']);
  const taxSum = draftTaxTotal(calc);
  out.push(['TAX_SUMMARY', '', 'Tổng thuế dự thảo', formatVnd(taxSum), taxSum ?? '', 'Not official']);
  out.push(['SOURCE', '', 'Snapshot created revision', data.source_revision, '', `Generated ${data.confirmed_at}`]);
  return out;
}

function safeMoneySum(left: number, right: number): number {
  if (!Number.isSafeInteger(left) || !Number.isSafeInteger(right)) throw new RangeError('Tax export amounts must be safe integer VND');
  const sum = BigInt(left) + BigInt(right);
  if (sum > BigInt(Number.MAX_SAFE_INTEGER) || sum < BigInt(Number.MIN_SAFE_INTEGER)) throw new RangeError('Tax export total exceeds safe integer VND');
  return Number(sum);
}

function activityExcluded(calculation: TaxDemoReturnData['calculation']): Array<[string, string]> {
  if (!Array.isArray(calculation.excluded_expense_ids)) return [];
  return (calculation.excluded_expense_ids as Array<{ id?: string; reason?: string }>).map(item => [item.id ?? '', item.reason ?? 'Excluded']);
}

export function buildTaxDemoCsv(data: TaxDemoReturnData): Buffer {
  const escape = (value: string | number) => {
    let text = String(value);
    if (typeof value === 'string' && /^[=+\-@]/.test(text.trimStart())) text = `'${text}`;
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
  const { config, source } = sourceForReturn(data);
  const document = new PDFDocument({ size: 'A4', margin: 44, info: { Title: 'BẢN NHÁP - DRAFT, not an official tax return', Subject: 'Synthetic tax sandbox output' } });
  document.font(resolve('assets/fonts/BeVietnamPro-Regular.ttf'));
  const chunks: Buffer[] = [];
  const complete = new Promise<Buffer>((resolve, reject) => {
    document.on('data', chunk => chunks.push(Buffer.from(chunk)));
    document.on('end', () => resolve(Buffer.concat(chunks)));
    document.on('error', reject);
  });
  document.fontSize(18).fillColor('#9b1c1c').text('BẢN NHÁP / DRAFT — KHÔNG PHẢI TỜ KHAI CHÍNH THỨC', { align: 'center' });
  document.moveDown().fontSize(10).fillColor('#111111').text(source);
  document.moveDown().fontSize(12).text(`Kỳ: ${data.start_date} đến ${data.end_date}`);
  document.text(`Mã hộ: ${data.household_id} | Kỳ: ${data.period_id}`);
  document.text(`Snapshot: ${data.snapshot_id ?? 'N/A'} | Revision Ledger: ${data.source_revision}`);
  document.text(`Phiên bản tham số: ${data.parameter_version} | Parameter ID: ${data.parameter_id ?? 'N/A'}`);
  document.text(`Doanh thu snapshot: ${formatVnd(data.revenue_vnd)} | Chi phí snapshot: ${formatVnd(data.expense_vnd)} | Bút toán: ${data.entry_count}`);
  document.moveDown().fontSize(13).text('Mẫu dự thảo tham khảo');
  for (const form of selectFormsForData(data, config))
    document.fontSize(9).text(`${form.code} — ${form.reason}`);
  document.moveDown().fontSize(13).text('Tổng hợp thuế dự thảo');
  document.fontSize(10).text(`GTGT đã khai: ${formatVnd(knownAmount(data.calculation.previously_declared_vat_vnd ?? data.draft_input?.previously_declared_vat_vnd))}`);
  document.text(`TNCN đã khai: ${formatVnd(knownAmount(data.calculation.previously_declared_pit_vnd ?? data.draft_input?.previously_declared_pit_vnd))}`);
  if ('vat_period_vnd' in data.calculation) {
    document.text(`GTGT kỳ này: ${formatVnd(knownAmount(data.calculation.vat_period_vnd))}`);
    document.text(`GTGT lũy kế: ${formatVnd(knownAmount(data.calculation.vat_ytd_vnd))}`);
  }
  document.text(`GTGT dự thảo còn phải nộp: ${formatVnd(data.calculation.vat_vnd)}`);
  document.text(`TNCN dự thảo còn phải nộp: ${formatVnd(data.calculation.pit_vnd)}`);
  document.text(`Tổng thuế dự thảo: ${formatVnd(draftTaxTotal(data.calculation))}`);
  document.moveDown().fontSize(13).text('Doanh thu theo ngành');
  const activityLines = Array.isArray(data.calculation.activity_lines) ? data.calculation.activity_lines as Array<Record<string, unknown>> : [];
  if (!activityLines.length) document.fontSize(9).text('Không có dữ liệu chi tiết ngành.');
  for (const line of activityLines) document.fontSize(9).text(`${String(line.industry_group)}: doanh thu kỳ ${formatVnd(knownAmount(line.period_revenue_vnd))}; doanh thu lũy kế ${formatVnd(knownAmount(line.revenue_ytd_vnd))}; chi phí đủ điều kiện lũy kế ${formatVnd(knownAmount(line.eligible_expense_ytd_vnd))}`);
  document.moveDown().fontSize(13).text('Bảng kê chi phí kỳ');
  const expenses = data.draft_input?.period_expenses ?? [];
  if (!expenses.length) document.fontSize(9).text('Không có chi phí trong dữ liệu dự thảo.');
  const excluded = new Map(activityExcluded(data.calculation));
  for (const expense of expenses) document.fontSize(8).text(`${String(expense.id)} | ${String(expense.activity_code ?? 'CHƯA GÁN NGÀNH')} | ${formatVnd(Number(expense.amount_vnd ?? 0))} | ${excluded.get(String(expense.id)) ?? String(expense.status ?? 'DRAFT')}`);
  const provenance = data.source === 'POSTED_LEDGER'
    ? 'Số liệu tổng hợp từ sổ và kỳ đã khai trong sandbox.'
    : 'Dữ liệu chi tiết do client cung cấp trong sandbox; tổng doanh thu kỳ đã đối chiếu với snapshot.';
  document.moveDown().fontSize(8).fillColor('#555555').text(`${provenance} ${data.confirmed_at ? 'Chốt lúc ' + data.confirmed_at + '.' : 'Bản xem trước chưa chốt.'}`);
  document.end();
  return complete;
}
