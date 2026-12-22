import { ForbiddenException, ServiceUnavailableException } from '@nestjs/common';
import { test, after } from 'node:test';
import assert from 'node:assert/strict';
import { TaxDemoService, assertTaxDemoEnvironment } from './tax-demo';
import { TaxParams } from './tax-params';

const params: TaxParams = {
  version: 'fixture-v1', status: 'DRAFT_UNVERIFIED', effective_from: '2026-01-01', threshold_vnd: 0,
  vat_base: 'FULL_REVENUE', pit_methods: ['RATIO_REVENUE'], filing_period: 'TO_BE_CONFIRMED',
  rates: { GOODS_DISTRIBUTION: { vat: 0.01, pit_revenue: 0.005 }, SERVICE: { vat: 0.05, pit_revenue: 0.02 },
    PRODUCTION_TRANSPORT: { vat: 0.03, pit_revenue: 0.015 }, RENTAL_AGENT: { vat: 0.05, pit_revenue: 0.05 },
    DIGITAL_CONTENT: { vat: 0.05, pit_revenue: 0.05 }, OTHER: { vat: 0.02, pit_revenue: 0.01 } },
  legal_basis: ['UNAPPROVED_TEST_FIXTURE'],
};
const principal = { household_id: 'demo-house', role: 'ADMIN' as const };

const original = { mode: process.env.NODE_ENV, enabled: process.env.TAX_DEMO_ENABLED, url: process.env.DATABASE_URL };
const service = new TaxDemoService({ query: async () => ({ rows: [] }) } as never);
function setDemoEnv() {
    process.env.NODE_ENV = 'test'; process.env.TAX_DEMO_ENABLED = 'true';
    process.env.DATABASE_URL = 'postgresql://localhost/taxbook_sales_test';
}
after(() => {
    if (original.mode === undefined) delete process.env.NODE_ENV; else process.env.NODE_ENV = original.mode;
    if (original.enabled === undefined) delete process.env.TAX_DEMO_ENABLED; else process.env.TAX_DEMO_ENABLED = original.enabled;
    if (original.url === undefined) delete process.env.DATABASE_URL; else process.env.DATABASE_URL = original.url;
});

test('calculates only as DEMO and previews confirmation without persisting or confirming', () => {
    setDemoEnv();
    const result = service.calculate(params, [{ sector_code: 'GOODS_DISTRIBUTION', vat_base_vnd: 100_000, pit_base_vnd: 100_000 }]);
    assert.deepEqual({ mode: result.mode, vat_vnd: result.vat_vnd, pit_vnd: result.pit_vnd, official: result.official }, { mode: 'DEMO', vat_vnd: 1_000, pit_vnd: 500, official: false });
    const preview = service.confirmPreview(result);
    assert.deepEqual({ status: preview.status, confirmed: preview.confirmed, official: preview.official, persisted: preview.persisted }, { status: 'DRAFT_PREVIEW', confirmed: false, official: false, persisted: false });
});

test('rejects approved parameters in demo calculation', () => {
    setDemoEnv();
    assert.throws(() => service.calculate({ ...params, status: 'APPROVED', id: 'approved', approved_by: 'someone' },
      [{ sector_code: 'OTHER', vat_base_vnd: 1, pit_base_vnd: 1 }]), ForbiddenException);
});

test('disables the demo route in production and outside the local test database', () => {
    process.env.NODE_ENV = 'production';
    assert.throws(() => assertTaxDemoEnvironment(), ServiceUnavailableException);
    process.env.NODE_ENV = 'test'; process.env.DATABASE_URL = 'postgresql://localhost/production';
    assert.throws(() => assertTaxDemoEnvironment(), ServiceUnavailableException);
});

test('permits parameter administration only to ADMIN role', async () => {
    setDemoEnv();
    await assert.rejects(service.listDrafts({ ...principal, role: 'OWNER' } as never), ForbiddenException);
});

test('admin-created tax parameters are forced to unverified draft and never carry an approver', async () => {
    setDemoEnv();
    let inserted: unknown[] = [];
    const writer = new TaxDemoService({ query: async (_sql: string, values: unknown[]) => { inserted = values; return { rows: [] }; } } as never);
    const result = await writer.createDraft(principal, { ...params, status: 'APPROVED', approved_by: 'caller-supplied' });
    assert.equal(result.id, inserted[0]);
    assert.match(result.id, /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i);
    assert.equal(result.status, 'DRAFT_UNVERIFIED');
    assert.equal(result.official, false);
    assert.equal(JSON.parse(String(inserted[4])).status, 'DRAFT_UNVERIFIED');
    assert.equal(JSON.parse(String(inserted[4])).approved_by, undefined);
});

test('threshold preview uses explicit fixture values and reports both boundaries without persistence', () => {
    setDemoEnv();
    assert.deepEqual(service.thresholdPreview(800, 1000), {
      revenue_vnd: 800, threshold_vnd: 1000, at_80_percent: true, at_100_percent: false,
      official: false, persisted: false,
      note: 'Demo comparison only; threshold and alert policy are not approved.',
    });
    assert.equal(service.thresholdPreview(1000, 1000).at_100_percent, true);
    assert.throws(() => service.thresholdPreview(1, 0), /positive demo threshold/);
});

test('demo calculation accepts each BA v2 industry and aggregates mixed-industry amounts', () => {
    setDemoEnv();
    const sectors = ['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'];
    const bases = sectors.map(sector_code => ({ sector_code, vat_base_vnd: 100_000, pit_base_vnd: 100_000 }));
    const result = service.calculate(params, bases);
    assert.deepEqual(result.lines.map(line => line.sector_code), sectors);
    assert.equal(result.vat_vnd, 21_000);
    assert.equal(result.pit_vnd, 15_000);
    assert.equal(result.official, false);
});

test('reminder preview is a date arithmetic preview only', () => {
    setDemoEnv();
    assert.deepEqual(service.reminderPreview('2026-12-20', '2026-12-22'), {
      today: '2026-12-20', due_on: '2026-12-22', days_until_due: 2,
      state: 'UPCOMING', official: false, persisted: false,
      note: 'Preview only; no filing deadline, reminder schedule, or delivery channel is defined.',
    });
});
