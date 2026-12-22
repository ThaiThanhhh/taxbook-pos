const assert = require('node:assert/strict');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');
const { randomUUID } = require('node:crypto');
const { readFile } = require('node:fs/promises');
const { resolve } = require('node:path');
const { sign } = require('jsonwebtoken');
const { createApp } = require('../dist/app');
const { Database } = require('../dist/common/database');
const { LedgerService } = require('../dist/modules/ledger/ledger.service');
const { LedgerSummaryService } = require('../dist/modules/ledger/ledger-summary.service');
const { TaxPeriodService } = require('../dist/modules/tax/tax-period.service');
const { lockHousehold } = require('../dist/modules/ledger/helpers');
const { migrate, migrationPlan } = require('../dist/rehearsal/migrations');
const { sandbox } = require('../dist/rehearsal/sandbox');

const A = 'demo-a', B = 'demo-b';
const date = '2026-10-30';
const range = { from: '2026-10-01', to: '2026-10-31' };
const payment = (method, amount_vnd) => [{ method, amount_vnd }];
const input = { sale_id: 'demo-sale', entry_date: date, amount_vnd: 150000,
  sector_code: 'SERVICE', payments: payment('QR_TRANSFER', 150000) };
const manual = { date, amount_vnd: 20000, category: 'supplies' };

async function openSession() {
  const fixture = await sandbox();
  let app, db, snapshotPool;
  async function close() {
    try {
      if (app) await app.close();
      else if (db) await db.onModuleDestroy();
    } finally {
      try { if (snapshotPool) await snapshotPool.onModuleDestroy(); }
      finally { await fixture.close(); }
    }
  }
  try {
    const migration = await migrate(fixture.pool, await migrationPlan());
    // Sandbox-only proposal: production still requires a migration number and review.
    await fixture.pool.query(await readFile(resolve(__dirname, '../migrations/proposals/ledger-partial-refund.sql'), 'utf8'));
    await fixture.pool.query(await readFile(resolve(__dirname, '../migrations/proposals/tax-demo-confirmation.sql'), 'utf8'));
    process.env.DATABASE_URL = fixture.connectionString;
    process.env.TAX_DEMO_ENABLED = 'true';
    process.env.REPORTS_MODE = 'DEMO';
    const secret = randomUUID() + randomUUID();
    process.env.JWT_SECRET = secret;
    process.env.JWT_ISSUER = 'taxbook-pos';
    process.env.JWT_AUDIENCE = 'taxbook-pos-api';
    process.env.TAX_CONFIG_DIR = resolve(__dirname, '../../config/tax');
    db = new Database();
    app = await createApp(db);
    await app.listen(0, '127.0.0.1');
    const base = (await app.getUrl()) + '/api/v1';
    const ledger = app.get(LedgerService);
    const summary = app.get(LedgerSummaryService);
    const tax = app.get(TaxPeriodService);
    function snapshotReader() {
      snapshotPool ??= new Database();
      return new TaxPeriodService(snapshotPool, new LedgerSummaryService(snapshotPool));
    }
    const period = randomUUID();
    const expenseKey = randomUUID();
    const ocrEntries = new Map();
    const sales = new Map();
    const periodB = randomUUID();
    let snapshotB, expense, ocr, snapshotId, matchedLine;
    let reportsResult = null;
    const events = [];
    await db.query('CREATE TABLE fake_sale(household_id text,id text,status text,PRIMARY KEY(household_id,id))');
    await db.query(`CREATE TABLE demo_household (
      id text PRIMARY KEY,
      name text NOT NULL,
      normalized_name text NOT NULL UNIQUE,
      created_at timestamptz NOT NULL DEFAULT now()
    )`);
    await db.query("INSERT INTO demo_household(id,name,normalized_name) VALUES ($1,'Hộ A','hộ a'),($2,'Hộ B','hộ b')", [A,B]);
    await db.query("INSERT INTO tax_period(id,household_id,label,start_date,end_date) VALUES ($1,$2,'2026-10',$3,$4),($5,$6,'2026-10',$3,$4)", [period,A,range.from,range.to,periodB,B]);
    await db.query(`CREATE TABLE IF NOT EXISTS products (
      id text PRIMARY KEY, household_id text NOT NULL, name text NOT NULL, unit text NOT NULL,
      price_vnd bigint NOT NULL, sector_code text NOT NULL
    )`);
    await db.query(`CREATE TABLE IF NOT EXISTS sales (
      id text PRIMARY KEY, household_id text NOT NULL, client_op_id text NOT NULL, device_id text NOT NULL,
      local_seq integer NOT NULL, total_vnd bigint NOT NULL, discount_vnd bigint NOT NULL DEFAULT 0,
      status text NOT NULL, client_created_at timestamptz NOT NULL
    )`);
    await db.query(`CREATE TABLE IF NOT EXISTS sale_items (
      id text PRIMARY KEY, sale_id text NOT NULL, line_no integer NOT NULL, product_id text NOT NULL,
      qty integer NOT NULL, unit_price_vnd bigint NOT NULL,
      line_total_vnd bigint GENERATED ALWAYS AS (qty::bigint * unit_price_vnd) STORED
    )`);
    const reportProductId = 'demo-report-product';
    const reportSaleId = 'demo-report-sale';
    await db.query("INSERT INTO products(id,household_id,name,unit,price_vnd,sector_code) VALUES ($1,$2,'Sản phẩm demo','cái',50000,'GOODS_DISTRIBUTION')", [reportProductId,A]);
    await db.query("INSERT INTO sales(id,household_id,client_op_id,device_id,local_seq,total_vnd,discount_vnd,status,client_created_at) VALUES ($1,$2,$3,$4,1,150000,0,'SYNCED','2026-10-30T03:00:00Z')", [reportSaleId,A,'demo-report-op','demo-report-device']);
    await db.query("INSERT INTO sale_items(id,sale_id,line_no,product_id,qty,unit_price_vnd) VALUES ($1,$2,1,$3,3,50000)", ['demo-report-item',reportSaleId,reportProductId]);

    function authorization(household, role) {
      return 'Bearer ' + sign({ household_id: household, role }, secret,
        { issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: '2m' });
    }
    async function request(path, { household = A, role = 'OWNER', method = 'GET', body, key = randomUUID(), status = 200 } = {}) {
      const headers = { 'Idempotency-Key': key };
      if (household) headers.authorization = authorization(household, role);
      let payload = body;
      if (body !== undefined && !(body instanceof FormData)) {
        headers['content-type'] = 'application/json';
        payload = JSON.stringify(body);
      }
      const response = await fetch(base + path, { method, headers, body: payload });
      const result = await response.json();
      if (response.status !== status && response.status >= 400) {
        throw Object.assign(new Error(result.error?.message || 'Backend rejected request'), { status: response.status, details: result.error });
      }
      assert.equal(response.status, status, JSON.stringify(result));
      return result;
    }
    const taxParameterFixture = JSON.parse(await readFile(resolve(__dirname,
      '../../config/tax/fixtures/tax-params.2026.2-draft.fixture.json'), 'utf8'));
    const taxParameter = await request('/admin/tax-param-sets', { role: 'ADMIN', method: 'POST', status: 201, body: taxParameterFixture });
    await request(`/tax/periods/${period}/parameter`, { role: 'ADMIN', method: 'POST', status: 200,
      body: { parameter_id: taxParameter.id } });
    async function postSale(household, posting, fail = false) {
      return db.transaction(async client => {
        await client.query("INSERT INTO fake_sale VALUES ($1,$2,'ACCEPTED') ON CONFLICT DO NOTHING", [household,posting.sale_id]);
        const posted = await ledger.recordSale(household, posting, client);
        if (fail) throw new Error('fixture caller rollback');
        return posted;
      });
    }
    async function upload(household = A, csvText) {
      const csv = csvText ?? await readFile(resolve(__dirname, '../tests/fixtures/demo-bank.csv'));
      const form = new FormData();
      form.append('file', new Blob([csv]), 'demo-bank.csv');
      return request('/bank-statements/import', { household, method: 'POST', body: form, status: 201 });
    }
    function requireStep(condition, message) {
      if (!condition) throw Object.assign(new Error(message), { status: 409 });
    }
    const actions = {
      async sale({ amount, sector = input.sector_code, cash = 0, transfer, profile = 'grocery', fixture = false } = {}) {
        const amount_vnd = amount ?? 150000;
        if (!Number.isSafeInteger(amount_vnd) || amount_vnd < 1) {
          throw Object.assign(new Error('Enter a positive integer VND amount.'), { status: 422 });
        }
        const qr = transfer ?? amount_vnd - cash;
        if (!Number.isSafeInteger(cash) || cash < 0 || !Number.isSafeInteger(qr) || qr < 0 || cash + qr !== amount_vnd) {
          throw Object.assign(new Error('Tiền mặt và chuyển khoản phải là số nguyên không âm, tổng đúng bằng số tiền giao dịch.'), { status: 422 });
        }
        const payments = [...(cash ? payment('CASH', cash) : []), ...(qr ? payment('QR_TRANSFER', qr) : [])];
        const posting = { ...input, sector_code: sector, sale_id: fixture ? input.sale_id : randomUUID(), amount_vnd, payments };
        const result = await postSale(A, posting);
        sales.set(posting.sale_id, { ...posting, profile, cancelled: false });
        return { ...result, sale_id: posting.sale_id, amount_vnd };
      },
      async duplicate({ id } = {}) {
        const sale = sales.get(id ?? [...sales.keys()].at(-1));
        requireStep(sale, 'Select a demo sale first.');
        const { cancelled, profile: _profile, ...posting } = sale;
        const before = await summary.range(A, range);
        const result = await postSale(A, posting);
        const after = await summary.range(A, range);
        assert.equal(result.duplicate, true);
        assert.deepEqual(after, before);
        return { ...result, before, after };
      },
      async rollback() {
        await assert.rejects(postSale(A, { ...input, sale_id: 'rollback' }, true), /fixture caller rollback/);
        const [row] = (await db.query("SELECT (SELECT count(*) FROM fake_sale WHERE id='rollback')::int AS sales,(SELECT count(*) FROM ledger_entry WHERE ref_id='rollback')::int AS ledger")).rows;
        assert.deepEqual(row, { sales: 0, ledger: 0 });
        return row;
      },
      async cancel({ id, fixture = false } = {}) {
        if (fixture) {
          const posting = { ...input, sale_id: 'cancel-sale', amount_vnd: 50000, payments: payment('CASH', 50000) };
          await postSale(A, posting);
          sales.set(posting.sale_id, { ...posting, profile: 'grocery', cancelled: false });
          id = posting.sale_id;
        }
        const sale = sales.get(id);
        requireStep(sale, 'Select a demo sale to reverse.');
        const reversed = await db.transaction(async client => {
          await client.query("UPDATE fake_sale SET status='CANCELLED' WHERE household_id=$1 AND id=$2", [A,id]);
          return ledger.reverseSale(A, id, 'Demo cancellation', client);
        });
        sale.cancelled = true;
        const allEntries = (await request('/ledger?limit=200')).items;
        const original = allEntries.filter(row => row.ref_id === id);
        const entries = [...original, ...allEntries.filter(row => row.ref_type === 'SALE_REVERSAL' &&
          original.some(source => source.id === row.ref_id))];
        assert.ok(entries.some(row => row.type === 'REVENUE' && row.amount_vnd === sale.amount_vnd));
        assert.ok(entries.some(row => row.type === 'REVENUE' && row.amount_vnd === -sale.amount_vnd));
        return { ...reversed, entries };
      },
      async refund({ id, amount_vnd } = {}) {
        const sale = sales.get(id);
        requireStep(sale, 'Chọn giao dịch cần hoàn tiền.');
        requireStep(!sale.cancelled, 'Giao dịch đã hủy không thể hoàn tiền.');
        const prior = await db.query('SELECT amount_vnd::text,payments FROM ledger_sale_refund WHERE household_id=$1 AND sale_id=$2', [A,id]);
        const refundedTotal = prior.rows.reduce((sum, row) => sum + Number(row.amount_vnd), 0);
        const remainingSale = sale.amount_vnd - refundedTotal;
        const refundAmount = amount_vnd ?? Math.floor(remainingSale / 2);
        if (!Number.isSafeInteger(refundAmount) || refundAmount < 1 || refundAmount > remainingSale) {
          throw Object.assign(new Error('Số tiền hoàn phải là số nguyên dương và không vượt số tiền còn lại.'), { status: 422 });
        }
        const originalByType = { CASH: 0, BANK: 0 };
        for (const paymentLine of sale.payments) {
          const kind = paymentLine.method === 'CASH' ? 'CASH' : 'BANK';
          originalByType[kind] += paymentLine.amount_vnd;
        }
        const refundedByType = { CASH: 0, BANK: 0 };
        for (const row of prior.rows) {
          const allocations = typeof row.payments === 'string' ? JSON.parse(row.payments) : row.payments;
          for (const allocation of allocations) refundedByType[allocation.method === 'CASH' ? 'CASH' : 'BANK'] += allocation.amount_vnd;
        }
        const cashAmount = Math.min(refundAmount, originalByType.CASH - refundedByType.CASH);
        const bankAmount = refundAmount - cashAmount;
        const payments = [
          ...(cashAmount ? [{ method: 'CASH', amount_vnd: cashAmount }] : []),
          ...(bankAmount ? [{ method: 'QR_TRANSFER', amount_vnd: bankAmount }] : []),
        ];
        const refundId = randomUUID();
        const posted = await db.transaction(client => ledger.refundSale(A, {
          refund_id: refundId, sale_id: id, entry_date: sale.entry_date, amount_vnd: refundAmount,
          sector_amounts: [{ sector_code: sale.sector_code, amount_vnd: refundAmount }],
          payments, reason: 'Demo partial refund',
        }, client));
        sale.refunded_vnd = refundedTotal + refundAmount;
        const totals = await summary.range(A, range);
        return { ...posted, refund_id: refundId, amount_vnd: refundAmount, totals,
          original_amount_vnd: sale.amount_vnd, refunded_vnd: sale.refunded_vnd };
      },
      async expense({ input, fixture = false } = {}) {
        const body = input ? { date: input.date, amount_vnd: input.amount_vnd, category: input.category,
          ...(input.vendor ? { vendor: input.vendor } : {}) } : manual;
        expense = await request('/expenses', { method: 'POST', body, key: fixture ? expenseKey : randomUUID(), status: 201 });
        const [stored] = (await db.query("SELECT amount_vnd::text FROM ledger_entry WHERE household_id=$1 AND ref_type='EXPENSE' AND ref_id=$2", [A,expense.id])).rows;
        assert.equal(stored.amount_vnd, String(body.amount_vnd));
        return expense;
      },
      async ocr() {
        const before = await summary.range(A, range);
        const draft = await request('/expenses', { method: 'POST',
          body: { ...manual, amount_vnd: 30000, source: 'OCR' }, status: 201 });
        assert.equal(draft.confirmed, false);
        ocr = draft;
        ocrEntries.set(draft.id, draft);
        const after = await summary.range(A, range);
        assert.deepEqual(after, before);
        return { ...ocr, expense_before: before.expense_vnd, expense_after: after.expense_vnd };
      },
      async confirm({ id } = {}) {
        if (id) ocr = ocrEntries.get(id);
        requireStep(ocr, 'Hãy tạo dữ liệu OCR nháp trước.');
        const path = '/expenses/' + ocr.id + '/confirm';
        const before = await summary.range(A, range);
        const alreadyConfirmed = ocr.confirmed;
        ocr = await request(path, { method: 'POST' });
        ocrEntries.set(ocr.id, ocr);
        const after = await summary.range(A, range);
        const replay = await request(path, { method: 'POST' });
        assert.equal(replay.id, ocr.id);
        assert.equal(ocr.confirmed, true);
        assert.equal(after.expense_vnd - before.expense_vnd, alreadyConfirmed ? 0 : 30000);
        assert.deepEqual(await summary.range(A, range), after);
        return { ...ocr, replay_id: replay.id, expense_after: after.expense_vnd };
      },
      async import({ csv } = {}) {
        if (csv !== undefined && (typeof csv !== 'string' || Buffer.byteLength(csv) > 1048576)) {
          throw Object.assign(new Error('CSV exceeds 1 MiB or is invalid.'), { status: 422 });
        }
        const first = await upload(A, csv);
        const replay = await upload(A, csv);
        assert.equal(replay.imported, 0);
        return { first, replay };
      },
      async match({ id, unmatch = false } = {}) {
        const lines = (await request('/bank-statements/matches')).items;
        const line = id ? lines.find(row => row.id === id) : lines[0];
        requireStep(line && (unmatch ? line.matched_ledger_id : line.suggested_ledger_id || line.matched_ledger_id),
          'Select a bank line with a suggested or existing match.');
        const body = unmatch ? { action: 'UNMATCH' } :
          { action: 'CONFIRM', ledger_id: line.matched_ledger_id || line.suggested_ledger_id };
        matchedLine = await request('/bank-statements/' + line.id + '/match', { method: 'POST', body });
        assert.equal(matchedLine.status, unmatch ? 'UNMATCHED' : 'MATCHED');
        return matchedLine;
      },
      async snapshot() {
        const saved = await tax.prepareSnapshot(A, period);
        assert.equal((await tax.prepareSnapshot(A, period)).id, saved.id);
        assert.equal(saved.official, false);
        assert.equal(saved.tax_result, null);
        snapshotId = saved.id;
        return saved;
      },
      async reload() {
        requireStep(snapshotId, 'Hãy tạo snapshot trước.');
        if (snapshotPool) {
          const previous = snapshotPool;
          snapshotPool = undefined;
          await previous.onModuleDestroy();
        }
        const snapshot = await snapshotReader().readSnapshot(A, snapshotId);
        const [row] = (await snapshotPool.query('SELECT revenue_vnd::text,expense_vnd::text FROM tax_draft_snapshot WHERE id=$1 AND household_id=$2',
          [snapshotId,A])).rows;
        assert.equal(row.revenue_vnd, String(snapshot.totals.revenue_vnd));
        assert.equal(row.expense_vnd, String(snapshot.totals.expense_vnd));
        return { connection: 'new PostgreSQL pool', snapshot, persisted_totals: row };
      },
      async edit() {
        requireStep(snapshotId && expense, 'Hãy tạo chi phí thủ công và snapshot trước.');
        await prepareOther();
        const before = await summary.range(A, range);
        await db.transaction(async client => {
          await lockHousehold(client, A);
          await client.query("UPDATE ledger_entry SET note=$1 WHERE household_id=$2 AND ref_type='EXPENSE' AND ref_id=$3",
            ['Demo note ' + randomUUID(), A, expense.id]);
        });
        const result = await tax.readSnapshot(A, snapshotId);
        assert.equal(result.stale, true);
        assert.deepEqual(await summary.range(A, range), before);
        return result;
      },
      async check() {
        requireStep(snapshotId, 'Hãy tạo snapshot trước.');
        return tax.readSnapshot(A, snapshotId);
      },
      async taxconfirm() {
        const prepared = await request(`/tax/demo/periods/${period}/snapshot`, { role: 'ADMIN', method: 'POST', status: 200 });
        const industries = ['GOODS_DISTRIBUTION', 'SERVICE', 'PRODUCTION_TRANSPORT', 'RENTAL_AGENT', 'DIGITAL_CONTENT', 'OTHER'];
        const rows = await db.query(`SELECT id,ref_type,ref_id,category,amount_vnd::float8 AS amount_vnd
          FROM ledger_entry WHERE household_id=$1 AND book='REVENUE' AND entry_date BETWEEN $2 AND $3
            AND category=ANY($4::text[])
            AND (ref_type IN ('SALE','SALE_REVERSAL') OR ref_type LIKE 'SALE_SECTOR:%') ORDER BY entry_date,id`,
        [A, range.from, range.to, industries]);
        const periodRevenueEvents = rows.rows.map(row => {
          const cancellation = row.ref_type === 'SALE_REVERSAL';
          return { id: row.id, activity_code: row.category, kind: cancellation ? 'CANCELLATION' : 'SALE',
            amount_vnd: Math.abs(Number(row.amount_vnd)), ...(cancellation ? { reverses_id: row.ref_id } : {}) };
        });
        const periodRevenue = periodRevenueEvents.reduce((total, event) =>
          total + (event.kind === 'CANCELLATION' ? -event.amount_vnd : event.amount_vnd), 0);
        assert.ok(periodRevenueEvents.length > 0 && periodRevenue === prepared.totals.revenue_vnd,
          'Tax Engine input must reflect the saved Ledger snapshot');
        const targets = [
          { bracket: 'B0', revenue_vnd: 999_999_999, pit_method: 'RATIO' },
          { bracket: 'B1', revenue_vnd: 2_000_000_000, pit_method: 'RATIO' },
          { bracket: 'B2', revenue_vnd: 20_000_000_000, pit_method: 'INCOME' },
          { bracket: 'B3', revenue_vnd: 60_000_000_000, pit_method: 'INCOME' },
        ];
        const calculationInput = (targetRevenue, pitMethod) => ({ as_of: range.to, pit_method: pitMethod,
          ytd_revenue_by_activity: targetRevenue === null ? {} : { SERVICE: targetRevenue - periodRevenue },
          ytd_eligible_expense_by_activity: {}, period_revenue_events: periodRevenueEvents, period_expenses: [],
          previously_declared_vat_vnd: 0, previously_declared_pit_vnd: 0 });
        bracketPreviews = [];
        for (const target of targets) {
          const preview = await request(`/tax/demo/periods/${period}/calculate`, { role: 'ADMIN', method: 'POST', status: 200,
            body: { snapshot_id: prepared.id, parameter_id: taxParameter.id,
              calculation_input: calculationInput(target.revenue_vnd, target.pit_method) } });
          assert.equal(preview.calculation.bracket_code, target.bracket, `BA bracket preview ${target.bracket}`);
          bracketPreviews.push({ ...preview.calculation, expected_bracket: target.bracket });
        }
        const result = await request(`/tax/demo/periods/${period}/confirm`, { role: 'ADMIN', method: 'POST', status: 200,
          key: taxConfirmationKey, body: { snapshot_id: prepared.id, parameter_id: taxParameter.id,
            calculation_input: calculationInput(null, 'RATIO') } });
        taxConfirmation = result;
        return { ...result, bracket_previews: bracketPreviews };
      },
      async taxalerts() {
        requireStep(taxParameter?.id, 'Demo parameter was not created.');
        taxAlerts = await request('/tax/demo/threshold-alerts/from-ba-config', { role: 'ADMIN', method: 'POST', status: 201,
          body: { parameter_id: taxParameter.id, tax_year: 2026 } });
        taxAlertHistory = await request('/tax/demo/threshold-alerts/history', { role: 'ADMIN' });
        return { alerts: taxAlerts, history: taxAlertHistory };
      },
      async taxreminder() {
        requireStep(taxParameter?.id, 'Demo parameter was not created.');
        taxReminderPlan = await request('/tax/demo/reminders/from-ba-config', { role: 'ADMIN', method: 'POST', status: 201,
          body: { parameter_id: taxParameter.id, period_end: '2026-12-31', timezone: 'Asia/Ho_Chi_Minh' } });
        taxReminders = await request('/tax/demo/reminders', { role: 'ADMIN' });
        return { plan: taxReminderPlan, reminders: taxReminders };
      },
      async reports() {
        const [dailyProfit, topProducts, cashflow] = await Promise.all([
          request('/reports/daily-profit?date=' + date),
          request('/reports/top-products?from=' + range.from + '&to=' + range.to + '&limit=5'),
          request('/reports/cashflow?from=' + range.from + '&to=' + range.to),
        ]);
        assert.equal(dailyProfit.revenue_vnd, 150000);
        assert.equal(dailyProfit.expense_vnd, 50000);
        assert.equal(topProducts.items[0]?.product_id, reportProductId);
        assert.equal(topProducts.items[0]?.revenue_vnd, 150000);
        reportsResult = { dailyProfit, topProducts, cashflow, fixture: 'DEMO-only Sales/Catalog rows' };
        return reportsResult;
      },
      async isolation() {
        await prepareOther();
        const other = await summary.range(B, range);
        assert.equal(other.revenue_vnd, 990000);
        assert.equal((await request('/bank-statements/matches', { household: B })).items.length, 0);
        const denied = await request('/expenses/' + snapshotB.ocrId + '/confirm', { household: A, method: 'POST', status: 404 });
        await assert.rejects(tax.readSnapshot(A, snapshotB.id), { status: 404 });
        if (ocr) await request('/expenses/' + ocr.id + '/confirm', { household: B, method: 'POST', status: 404 });
        if (snapshotId) await assert.rejects(tax.readSnapshot(B, snapshotId), { status: 404 });
        const fresh = await tax.readSnapshot(B, snapshotB.id);
        assert.equal(fresh.stale, false);
        return { household_a: await summary.range(A, range), household_b: other, cross_snapshot_status: 404,
          cross_ocr_status: 404, cross_ocr_response: denied, household_a_stale: snapshotId ? (await tax.readSnapshot(A, snapshotId)).stale : null,
          household_b_stale: fresh.stale };
      },
      async security({ viewHousehold = A } = {}) {
        const denied = await request('/ledger', { household: null, status: 401 });
        const allowed = await request('/ledger', { household: viewHousehold });
        const staff = await request('/ledger', { household: viewHousehold, role: 'STAFF', status: 403 });
        return { missing_token_status: 401, missing_token: denied, valid_owner_status: 200, staff_status: 403, staff,
          visible_entries: allowed.items.length, migration };
      },
      async migration() {
        const test = resolve(__dirname, '../dist/rehearsal/migrations.test.js');
        const { stdout } = await promisify(execFile)(process.execPath, ['--test', '--test-reporter=tap', test], { timeout: 30000 });
        assert.match(stdout, /^# fail 0$/m);
        assert.match(stdout, /^# skipped 0$/m);
        const tests = Number(stdout.match(/^# pass (\d+)$/m)?.[1]);
        assert.ok(tests >= 3);
        return { passed: true, tests, cases: stdout.split(/\r?\n/).filter(line => line.startsWith('ok ')) };
      },
      async concurrent() {
        const household = 'demo-concurrent';
        const posting = { ...input, sale_id: randomUUID() };
        const results = await Promise.all([postSale(household, posting), postSale(household, posting)]);
        assert.equal(results.filter(result => !result.duplicate).length, 1);
        assert.equal((await request('/ledger?limit=200', { household })).items.filter(row => row.ref_id === posting.sale_id).length, 2);
        return results;
      },
      async locked() {
        const household = 'demo-locked-' + randomUUID();
        await postSale(household, input);
        await upload(household);
        const line = (await request('/bank-statements/matches', { household })).items[0];
        const path = '/bank-statements/' + line.id + '/match';
        const original = await request(path, { household, method: 'POST',
          body: { action: 'CONFIRM', ledger_id: line.suggested_ledger_id } });
        const paramId = randomUUID();
        await db.transaction(async client => {
          await lockHousehold(client, household);
          // Satisfy the schema constraint with an empty parameter fixture, as in the integration suite.
          await client.query("INSERT INTO tax_param_set(id,version,effective_from,status,approved_by,payload) VALUES ($1,$2,'2026-01-01','APPROVED','fixture','{}')",
            [paramId, 'demo-' + paramId]);
          await client.query("INSERT INTO tax_period(id,household_id,label,start_date,end_date,status,param_set_id,vat_vnd,pit_vnd) VALUES ($1,$2,'2026-10',$3,$4,'CONFIRMED',$5,0,0)",
            [randomUUID(),household,range.from,range.to,paramId]);
        });
        const denied = await request(path, { household, method: 'POST', body: { action: 'UNMATCH' }, status: 409 });
        assert.equal(denied.error.code, 'PERIOD_LOCKED');
        assert.equal((await request('/bank-statements/matches', { household })).items[0].matched_ledger_id, original.matched_ledger_id);
        return { status: 409, ...denied };
      },
    };

    async function prepareOther() {
      if (snapshotB) return;
      await postSale(B, { ...input, amount_vnd: 990000, payments: payment('CASH', 990000) });
      const draft = await request('/expenses', { household: B, method: 'POST', status: 201,
        body: { ...manual, source: 'OCR' } });
      const saved = await tax.prepareSnapshot(B, periodB);
      snapshotB = { id: saved.id, ocrId: draft.id };
    }

    async function households() {
      return (await db.query('SELECT id,name FROM demo_household ORDER BY created_at,id')).rows;
    }
    async function hasHousehold(household) {
      return (await db.query('SELECT 1 FROM demo_household WHERE id=$1', [household])).rowCount === 1;
    }
    async function createHousehold(name) {
      if (typeof name !== 'string') throw Object.assign(new Error('Tên hộ kinh doanh không hợp lệ.'), { status: 422 });
      const normalized = name.trim().normalize('NFC');
      if (normalized.length < 2 || normalized.length > 80 || /[\u0000-\u001f\u007f]/.test(normalized)) {
        throw Object.assign(new Error('Tên hộ phải có từ 2 đến 80 ký tự.'), { status: 422 });
      }
      const id = 'demo-user-' + randomUUID();
      try {
        await db.transaction(async client => {
          await client.query('INSERT INTO demo_household(id,name,normalized_name) VALUES ($1,$2,$3)',
            [id, normalized, normalized.toLocaleLowerCase('vi-VN')]);
          await client.query("INSERT INTO tax_period(id,household_id,label,start_date,end_date) VALUES ($1,$2,'2026-10',$3,$4)",
            [randomUUID(),id,range.from,range.to]);
        });
      } catch (error) {
        if (error.code === '23505') throw Object.assign(new Error('Tên hộ này đã tồn tại trong phiên demo.'), { status: 409 });
        throw error;
      }
      return { id, name: normalized };
    }

    async function state(selected = range, { household = A, book, ledgerFrom, ledgerTo } = {}) {
      const householdList = await households();
      const householdInfo = householdList.find(row => row.id === household);
      if (!householdInfo) throw Object.assign(new Error('Hộ demo không tồn tại.'), { status: 404 });
      const query = new URLSearchParams({ limit: '200' });
      for (const [key, value] of [['book',book],['from',ledgerFrom],['to',ledgerTo]]) {
        if (value) query.set(key, value);
      }
      const id = household === A ? snapshotId : household === B ? snapshotB?.id : undefined;
      const [entries, totals, day, month, bank, snapshot] = await Promise.all([
        request('/ledger?' + query, { household }), summary.range(household, selected),
        summary.buckets(household, selected, { by: 'DAY' }), summary.buckets(household, selected, { by: 'MONTH' }),
        request('/bank-statements/matches', { household }), id ? snapshotReader().readSnapshot(household, id) : null,
      ]);
      return { ledger: entries.items, totals, day, month, bank: bank.items, snapshot, household,
        household_name: householdInfo.name, households: householdList,
        tax_demo: household === A ? { parameter: taxParameter, confirmation: taxConfirmation, bracket_previews: bracketPreviews, alerts: taxAlerts,
          alert_history: taxAlertHistory, reminders: taxReminders, reminder_plan: taxReminderPlan } : null,
        reports: household === A ? reportsResult : null,
        sales: household === A ? [...sales].map(([id, value]) => ({ id, amount_vnd: value.amount_vnd,
          sector_code: value.sector_code, payments: value.payments, profile: value.profile, cancelled: value.cancelled,
          refunded_vnd: value.refunded_vnd ?? 0 })) : [],
        ocrEntries: household === A ? [...ocrEntries.values()] : [], expense: household === A ? expense : null, ocr: household === A ? ocr : null, matchedLine: household === A ? matchedLine : null, events: household === A ? events.slice(-100) : [] };
    }
    const taxConfirmationKey = randomUUID();
    let taxConfirmation = null, bracketPreviews = null, taxAlerts = null, taxAlertHistory = null, taxReminders = null, taxReminderPlan = null;
    async function returnDraft(format, household = A) {
      if (!['pdf','xlsx','csv'].includes(format)) throw Object.assign(new Error('format must be pdf, xlsx, or csv'), { status: 400 });
      if (household !== A) throw Object.assign(new Error('Tax return drafts are available only for demo household A.'), { status: 403 });
      requireStep(taxConfirmation, 'Confirm the sandbox period before exporting a draft.');
      const response = await fetch(`${base}/tax/demo/periods/${period}/return-draft?format=${format}`, {
        headers: { authorization: authorization(A, 'ADMIN') },
      });
      if (!response.ok) {
        const error = await response.json();
        throw Object.assign(new Error(error.error?.message ?? 'Tax return draft export failed.'), { status: response.status });
      }
      return { type: response.headers.get('content-type') ?? 'application/octet-stream',
        disposition: response.headers.get('content-disposition') ?? `attachment; filename=tax-return-demo.${format}`,
        data: Buffer.from(await response.arrayBuffer()) };
    }
    async function act(action, payload) {
      if (!Object.hasOwn(actions, action)) throw Object.assign(new Error('Unknown demo action.'), { status: 404 });
      const result = await actions[action](payload);
      if (action === 'duplicate') assert.equal(result.duplicate, true);
      events.push({ action, result });
      if (events.length > 100) events.shift();
      return result;
    }
    async function run() {
      for (const action of ['sale','duplicate','rollback','expense','ocr','confirm','cancel','import','match',
        'snapshot','reload','edit','check','isolation','security','concurrent','locked','migration','taxconfirm','taxalerts','taxreminder','reports']) {
        if (action === 'snapshot') events.push({ action: 'summary', result: await summary.range(A, range) });
        await act(action, { fixture: true });
      }
      const result = await state();
      assert.deepEqual(result.totals, { revenue_vnd: 150000, expense_vnd: 50000, entry_count: 5 });
      assert.equal(result.snapshot.source_revision, '8');
      assert.equal(result.snapshot.current_source_revision, '9');
      assert.equal(result.snapshot.stale, true);
      return { verified: true, totals: result.totals, source_revision: result.snapshot.source_revision,
        current_revision: result.snapshot.current_source_revision };
    }
    async function ledgerProof() {
      const api = await state(range, { book: 'REVENUE', ledgerFrom: date, ledgerTo: date });
      const [stored] = (await db.query("SELECT count(*)::int AS count FROM ledger_entry WHERE household_id=$1 AND book='REVENUE' AND entry_date=$2", [A,date])).rows;
      assert.equal(api.ledger.length, stored.count);
      assert.equal(stored.count, 1);
      assert.equal(api.ledger[0].amount_vnd, 150000);
      return { api: api.ledger[0], postgres_count: stored.count };
    }
    return { close, act, state, run, ledgerProof, households, hasHousehold, createHousehold, returnDraft };
  } catch (error) {
    await close();
    throw error;
  }
}

module.exports = { openSession };
