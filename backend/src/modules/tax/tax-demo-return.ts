import PDFDocument from 'pdfkit';
import { zipSync, strToU8 } from 'fflate';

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
  confirmed_at: string;
  calculation: { vat_vnd: number | null; pit_vnd: number; total_tax_vnd?: number | null; [key: string]: unknown };
}

function rows(data: TaxDemoReturnData): Array<[string, string | number]> {
  return [
    ['Document status', 'DEMO DRAFT - NOT AN OFFICIAL TAX RETURN'],
    ['Period start', data.start_date],
    ['Period end', data.end_date],
    ['Revenue (VND)', data.revenue_vnd],
    ['Expense (VND)', data.expense_vnd],
    ['Ledger entries', data.entry_count],
    ['Tax parameter version', data.parameter_version],
    ['Ledger source revision', data.source_revision],
    ['Demo VAT result (VND)', data.calculation.vat_vnd ?? 'UNSPECIFIED'],
    ['Demo PIT result (VND)', data.calculation.pit_vnd],
    ['Demo total result (VND)', data.calculation.total_tax_vnd ?? (data.calculation.vat_vnd === null ? 'UNSPECIFIED' : data.calculation.vat_vnd + data.calculation.pit_vnd)],
    ['Demo confirmed at', data.confirmed_at],
    ['Household reference', data.household_id],
    ['Period reference', data.period_id],
  ];
}

export function buildTaxDemoXlsx(data: TaxDemoReturnData): Buffer {
  const xml = (value: string) => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');
  const cell = (reference: string, value: string | number) => typeof value === 'number'
    ? `<c r="${reference}"><v>${value}</v></c>`
    : `<c r="${reference}" t="inlineStr"><is><t xml:space="preserve">${xml(value)}</t></is></c>`;
  const sheetRows = rows(data).map(([label, value], index) =>
    `<row r="${index + 1}">${cell(`A${index + 1}`, label)}${cell(`B${index + 1}`, value)}</row>`).join('');
  const files: Record<string, Uint8Array> = {
    '[Content_Types].xml': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>'),
    '_rels/.rels': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'),
    'xl/workbook.xml': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Demo Return" sheetId="1" r:id="rId1"/></sheets></workbook>'),
    'xl/_rels/workbook.xml.rels': strToU8('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>'),
    'xl/worksheets/sheet1.xml': strToU8(`<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><dimension ref="A1:B${rows(data).length}"/><sheetData>${sheetRows}</sheetData></worksheet>`),
  };
  return Buffer.from(zipSync(files, { level: 6 }));
}

export async function buildTaxDemoPdf(data: TaxDemoReturnData): Promise<Buffer> {
  const document = new PDFDocument({ size: 'A4', margin: 52, info: { Title: 'DEMO DRAFT - Not an official tax return', Subject: 'Synthetic tax sandbox output' } });
  const chunks: Buffer[] = [];
  const complete = new Promise<Buffer>((resolve, reject) => {
    document.on('data', chunk => chunks.push(Buffer.from(chunk)));
    document.on('end', () => resolve(Buffer.concat(chunks)));
    document.on('error', reject);
  });
  document.fontSize(19).fillColor('#9b1c1c').text('DEMO DRAFT - NOT AN OFFICIAL TAX RETURN', { align: 'center' });
  document.moveDown().fontSize(12).fillColor('#111111').text(`Period: ${data.start_date} to ${data.end_date}`);
  document.text(`Parameter version: ${data.parameter_version}`);
  document.text(`Ledger source revision: ${data.source_revision}`);
  document.text(`Revenue (VND): ${data.revenue_vnd.toLocaleString('en-US')}`);
  document.text(`Expense (VND): ${data.expense_vnd.toLocaleString('en-US')}`);
  document.text(`Ledger entries: ${data.entry_count}`);
  document.moveDown().text(`Demo VAT result (VND): ${data.calculation.vat_vnd === null ? 'UNSPECIFIED' : data.calculation.vat_vnd.toLocaleString('en-US')}`);
  document.text(`Demo PIT result (VND): ${data.calculation.pit_vnd.toLocaleString('en-US')}`);
  const total = data.calculation.total_tax_vnd ?? (data.calculation.vat_vnd === null ? null : data.calculation.vat_vnd + data.calculation.pit_vnd);
  document.text(`Demo total result (VND): ${total === null ? 'UNSPECIFIED' : total.toLocaleString('en-US')}`);
  document.moveDown().fontSize(9).fillColor('#555555').text(`Synthetic sandbox output. Household ${data.household_id}; period ${data.period_id}. Created ${data.confirmed_at}.`);
  document.end();
  return complete;
}
