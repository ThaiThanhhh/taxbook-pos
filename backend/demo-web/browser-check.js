async page => {
  const origin = await page.evaluate(() => location.origin);
  const screenshots = 'backend/demo-web/screenshots';
  const errors = [];
  const issues = [];
  const actions = [];
  const ensure = (condition, message) => { if (!condition) throw new Error(message); };
  page.on('pageerror', error => errors.push(error.message));
  page.on('console', entry => { if (entry.type() === 'error') errors.push(entry.text()); });
  page.on('requestfailed', request => {
    if (!new URL(request.url()).pathname.startsWith('/tax/return-draft')) issues.push(request.url());
  });
  page.on('response', response => { if (response.status() >= 400) issues.push(response.status() + ' ' + response.url()); });
  await page.setViewportSize({ width: 1440, height: 1000 });
  await page.goto(origin);
  await page.locator('[data-status=online]').waitFor();

  async function view(id) {
    await page.locator('#navigation a[href="#' + id + '"]').click();
    await page.locator('#navigation a[href="#' + id + '"][aria-current=page]').waitFor();
    await page.locator('h1').waitFor();
  }
  async function act(name) {
    const [response] = await Promise.all([
      page.waitForResponse(result => new URL(result.url()).pathname === '/action/' + name && result.request().method() === 'POST'),
      page.locator('[data-action=' + name + ']').click(),
    ]);
    ensure(response.status() === 200, name + ' failed: ' + response.status());
    await page.locator('#feedback[data-kind=success]').filter({ hasText: /Đã xử lý/ }).waitFor();
    actions.push(name);
    return response.json();
  }
  async function capture(name, fullPage = false) {
    await page.screenshot({ path: screenshots + '/' + name + '.png', fullPage });
  }

  await view('auto');
  const reset = await act('reset');
  ensure(reset.state.totals.entry_count === 0, 'Reset retained entries');
  await view('sales');
  await page.getByLabel('Tổng giao dịch VNĐ').fill('0');
  const [denied] = await Promise.all([
    page.waitForResponse(response => new URL(response.url()).pathname === '/action/sale'),
    page.locator('[data-action=sale]').click(),
  ]);
  ensure(denied.status() === 422, 'Invalid sale was accepted');
  await page.locator('#feedback[data-kind=error]').waitFor();
  await page.getByLabel('Tổng giao dịch VNĐ').fill('150000');
  ensure(!(await act('sale')).result.duplicate, 'First sale considered duplicate');
  ensure((await act('duplicate')).result.duplicate, 'Retry not recognized');
  ensure((await act('rollback')).result.ledger === 0, 'Rollback left a posting');
  await page.getByLabel('Tổng giao dịch VNĐ').fill('50000');
  await page.getByLabel('Chuyển khoản VNĐ').fill('50000');
  const second = await act('sale');
  await page.getByLabel('Giao dịch đã tạo').selectOption(second.result.sale_id);
  const cancelled = await act('cancel');
  ensure(cancelled.result.entries.some(row => row.amount_vnd === -50000), 'Reversal absent');
  await page.getByLabel('Tổng giao dịch VNĐ').fill('100000');
  await page.getByLabel('Tiền mặt VNĐ').fill('40000');
  await page.getByLabel('Chuyển khoản VNĐ').fill('60000');
  const refundable = await act('sale');
  await page.getByLabel('Giao dịch đã tạo').selectOption(refundable.result.sale_id);
  await page.getByLabel('Số tiền hoàn VNĐ').fill('40000');
  const refund = await act('refund');
  ensure(refund.result.amount_vnd === 40000, 'Partial refund amount mismatch');
  ensure(refund.result.totals.revenue_vnd === refundable.state.totals.revenue_vnd - 40000, 'Refund did not reduce net revenue');
  ensure(refund.state.ledger.some(row => row.ref_type === 'SALE_REFUND_PAYMENT' && row.type === 'CASH' && row.amount_vnd === -40000), 'Split-payment refund adjustment missing');
  await capture('09-refund');
  await view('ledger');
  ensure(await page.getByRole('table', { name: 'Bảng bút toán' }).count() === 1, 'Ledger table missing');
  await page.getByLabel('Từ ngày').fill('2026-10-30');
  await page.getByLabel('Đến ngày').fill('2026-10-30');
  await page.getByLabel('Loại bút toán').selectOption('REVENUE');
  const [ledgerResponse] = await Promise.all([
    page.waitForResponse(response => response.url().includes('book=REVENUE')),
    page.getByRole('button', { name: 'Lọc sổ' }).click(),
  ]);
  ensure((await ledgerResponse.json()).ledger.every(row => row.book === 'REVENUE'), 'Ledger filters not applied');
  await view('expense');
  await page.getByLabel('Số tiền VNĐ').fill('20000');
  await page.getByLabel('Ngày chi').fill('2026-10-30');
  await page.getByLabel('Danh mục').fill('van-phong');
  await page.getByLabel('Nhà cung cấp').fill('Nha cung cap demo');
  ensure((await act('expense')).state.totals.expense_vnd === 20000, 'Manual expense missing');
  await view('ocr');
  const draft = await act('ocr');
  ensure(!draft.result.confirmed && draft.state.totals.expense_vnd === 20000, 'Unconfirmed OCR posted');
  const confirmed = await act('confirm');
  ensure(confirmed.result.confirmed && confirmed.state.totals.expense_vnd === 50000, 'OCR confirmation wrong');
  ensure((await act('confirm')).state.totals.expense_vnd === 50000, 'OCR confirmation duplicated');
  await view('bank');
  const imported = await act('import');
  ensure(imported.result.first.imported === 1 && imported.result.replay.imported === 0, 'CSV import/replay wrong');
  ensure(imported.state.bank[0].suggested_ledger_id, 'Suggestion missing');
  ensure((await act('match')).result.status === 'MATCHED', 'Confirmed match missing');
  ensure((await act('locked')).result.error.code === 'PERIOD_LOCKED', 'Locked period not enforced');
  const [unmatch] = await Promise.all([
    page.waitForResponse(result => new URL(result.url()).pathname === '/action/match'),
    page.locator('[data-action=unmatch]').click(),
  ]);
  ensure((await unmatch.json()).result.status === 'UNMATCHED', 'Unmatch failed');
  await page.locator('#feedback[data-kind=success]').filter({ hasText: 'Đã xử lý · Bỏ đối soát' }).waitFor();
  await page.getByLabel('Chọn file CSV').setInputFiles({
    name: 'demo-custom.csv', mimeType: 'text/csv',
    buffer: Buffer.from('txn_date,amount_vnd,description\n2026-10-30,12345,Demo upload'),
  });
  const [uploaded] = await Promise.all([
    page.waitForResponse(result => new URL(result.url()).pathname === '/action/import'),
    page.locator('[data-action=upload]').click(),
  ]);
  ensure((await uploaded.json()).result.first.imported === 1, 'File upload failed');
  await capture('02-bank');

  await view('summary');
  await page.getByLabel('Từ ngày').fill('2026-10-30');
  await page.getByLabel('Đến ngày').fill('2026-10-30');
  const [filtered] = await Promise.all([
    page.waitForResponse(response => response.url().includes('/state?from=2026-10-30')),
    page.getByRole('button', { name: 'Áp dụng' }).click(),
  ]);
  const aggregation = await filtered.json();
  ensure(filtered.ok() && aggregation.totals.revenue_vnd === 210000 && aggregation.totals.entry_count === 7 &&
    aggregation.day.items[0].bucket === '2026-10-30' && aggregation.month.items[0].bucket === '2026-10', 'Aggregation mismatch');

  await view('tax');
  const first = await act('snapshot');
  ensure(first.result.status === 'DRAFT' && first.result.official === false && first.result.tax_result === null, 'Draft state mismatch');
  ensure((await act('snapshot')).result.id === first.result.id, 'Duplicate created another snapshot');
  const reload = await act('reload');
  ensure(reload.result.snapshot.stale === false && reload.result.persisted_totals.revenue_vnd === '210000', 'Read from new pool failed');
  await capture('03-snapshot-fresh');
  await act('edit');
  const checked = await act('check');
  ensure(checked.result.stale === true && Number(checked.result.current_source_revision) === Number(checked.result.source_revision) + 1, 'Stale mismatch');
  await capture('04-snapshot-stale');

  await view('security');
  const jwt = await act('security');
  ensure(jwt.result.staff_status === 403 && jwt.result.unauthenticated_status === 401 && jwt.result.valid_owner_status === 200, 'JWT statuses wrong');
  const other = await act('isolation');
  ensure(other.result.household_b.revenue_vnd === 990000 && other.result.cross_snapshot_status === 404, 'Household check failed');
  ensure(other.result.household_a_stale && other.result.household_b_stale === false, 'Freshness isolation failed');
  const [householdResponse] = await Promise.all([
    page.waitForResponse(response => response.url().includes('household=demo-b')),
    page.getByLabel('Hộ đang xem').selectOption('demo-b'),
  ]);
  ensure((await householdResponse.json()).totals.revenue_vnd === 990000, 'Household switch failed');
  const securityB = await act('security');
  ensure(securityB.state.household === 'demo-b' && securityB.state.totals.revenue_vnd === 990000,
    'POST replaced household B with household A');
  await view('tax');
  await page.getByText('Còn mới · Fresh').waitFor();
  let release;
  const held = new Promise(resolve => { release = resolve; });
  const delayed = '**/state?household=demo-a';
  await page.route(delayed, async route => { await held; await route.continue(); }, { times: 1 });
  try {
    await page.getByLabel('Hộ đang xem').selectOption('demo-a');
    ensure(await page.getByLabel('Hộ đang xem').isDisabled(), 'Household switch not locked while loading');
    ensure(await page.getByText('Còn mới · Fresh').count() === 0, 'Previous household visible during load');
  } finally { release(); }
  await page.getByText('Đã lỗi thời · Stale').waitFor();
  await view('security');
  for (let id = 1; id <= 12; id++) {
    const [verified] = await Promise.all([
      page.waitForResponse(response => response.url().endsWith('/verify/' + id)),
      page.locator('[data-verify="' + id + '"]').click(),
    ]);
    ensure(verified.ok(), 'Acceptance ' + id + ': ' + JSON.stringify(await verified.json()));
    await page.getByRole('heading', { name: 'Nghiệm thu ' + id + '/12', exact: true }).waitFor();
  }
  const acceptanceTable = page.getByRole('table', { name: 'Kiểm tra trên PostgreSQL cô lập' });
  await acceptanceTable.getByText('Schema PostgreSQL sạch, độc lập với phiên demo đang mở').first().waitFor();
  await capture('06-acceptance');
  const concurrent = await act('concurrent');
  ensure(concurrent.result.filter(item => item.duplicate).length === 1, 'Concurrent duplicate check failed');
  ensure((await act('migration')).result.tests === 3, 'Migration suite not green');
  await view('sales');
  for (const code of ['GOODS_DISTRIBUTION','SERVICE','PRODUCTION_TRANSPORT','RENTAL_AGENT','DIGITAL_CONTENT','OTHER']) {
    ensure(!(await page.locator('select[name="sector"] option[value="' + code + '"]').isDisabled()), code + ' must be enabled in sandbox');
  }
  await page.getByLabel('Cửa hàng mô phỏng').selectOption('repair');
  ensure(await page.getByLabel('Nhóm ngành').inputValue() === 'SERVICE', 'Repair shop sector mapping missing');
  await page.getByLabel('Cửa hàng mô phỏng').selectOption('grocery');
  await page.getByLabel('Nhóm ngành').selectOption('GOODS_DISTRIBUTION');
  await page.getByLabel('Tổng giao dịch VNĐ').fill('100000');
  await page.getByLabel('Tiền mặt VNĐ').fill('40000');
  ensure(await page.getByLabel('Chuyển khoản VNĐ').inputValue() === '60000', 'Payment split did not balance after cash input');
  const splitSale = await act('sale');
  await page.getByLabel('Giao dịch đã tạo').selectOption(splitSale.result.sale_id);
  const splitCancellation = await act('cancel');
  const cashRows = splitCancellation.result.entries.filter(row => row.type === 'CASH');
  const bankRows = splitCancellation.result.entries.filter(row => row.type === 'BANK');
  ensure(cashRows.some(row => row.amount_vnd === 40000) && cashRows.some(row => row.amount_vnd === -40000), 'Split cash payment or reversal missing');
  ensure(bankRows.some(row => row.amount_vnd === 60000) && bankRows.some(row => row.amount_vnd === -60000), 'Split transfer payment or reversal missing');
  ensure(await page.getByRole('table', { name: 'Giao dịch theo cửa hàng' }).getByText('Đã hủy · có reversal').count() >= 1,
    'Cancelled shop transaction should show its reversal status');
  await capture('08-split-payment-reversal');
  await view('auto');
  const all = await act('run');
  ensure(all.result.verified && all.state.events.length === 23, 'Automatic flow incomplete');
  ensure(all.state.reports?.dailyProfit?.profit_vnd === 100000, 'Daily Profit report missing');
  ensure(all.state.reports?.topProducts?.items?.[0]?.name === 'Sản phẩm demo', 'Top Products report missing');
  ensure(all.state.reports?.cashflow?.items?.length > 0, 'Cashflow report missing');
  ensure(all.state.tax_demo.confirmation?.official === false, 'Tax demo was marked official');
  ensure(all.state.tax_demo.alerts?.policy_version === '2026.2-draft' &&
    all.state.tax_demo.alerts?.threshold_vnd === 1000000000, 'Threshold alert did not use the BA v2 draft policy');
  ensure(all.state.tax_demo.reminder_plan?.policy_version === '2026.2-draft' &&
    all.state.tax_demo.reminder_plan?.bracket_code === 'B0', 'Reminder plan did not derive B0 from annual Ledger revenue');
  ensure(all.state.tax_demo.alerts?.items.every(item => item.delivered === false), 'A demo alert was sent');
  ensure(all.state.tax_demo.reminders?.items.every(item => item.delivered === false), 'A demo reminder was sent');
  ensure(all.state.tax_demo.reminders?.items.length === 3 &&
    all.state.tax_demo.reminders.items.every(item => item.period_label === '2026' && item.due_on === '2027-02-01' &&
      [7, 3, 1].includes(item.days_before)), 'BA v2 annual notice schedule or 7/3/1 reminders missing');
  await view('reports');
  const vnd = amount => new Intl.NumberFormat('vi-VN').format(amount) + ' ₫';
  const profitTable = page.getByRole('table', { name: 'Lợi nhuận ngày' });
  const dailyCells = await profitTable.locator('tbody').innerText();
  for (const amount of [all.state.reports.dailyProfit.revenue_vnd, all.state.reports.dailyProfit.expense_vnd,
    all.state.reports.dailyProfit.profit_vnd]) ensure(dailyCells.includes(vnd(amount)), 'Displayed daily profit does not match API: ' + dailyCells);
  const productsTable = page.getByRole('table', { name: 'Sản phẩm bán chạy' });
  await productsTable.getByRole('cell', { name: 'Sản phẩm demo' }).waitFor();
  for (const product of all.state.reports.topProducts.items) {
    const row = productsTable.getByRole('row').filter({ hasText: product.name });
    ensure(await row.getByText(String(product.qty)).count() === 1 && await row.getByText(vnd(product.revenue_vnd)).count() === 1,
      'Displayed top product does not match API: ' + product.name);
  }
  const cashflowTable = page.getByRole('table', { name: 'Dòng tiền' });
  const cashflowCells = await cashflowTable.locator('tbody').innerText();
  for (const item of all.state.reports.cashflow.items) {
    ensure(cashflowCells.includes(item.date) && cashflowCells.includes(vnd(item.inflow_vnd)) && cashflowCells.includes(vnd(item.outflow_vnd)),
      'Displayed cashflow does not match API: ' + JSON.stringify(item));
  }
  await view('tax');
  await page.getByText('Tax API sandbox · không chính thức').waitFor();
  await page.getByText('2026.2-draft', { exact: true }).first().waitFor();
  await page.getByText('2027-02-01', { exact: true }).first().waitFor();
  const taxConfig = all.state.tax_config;
  ensure(taxConfig?.schema_version === 2 && taxConfig.version === '2026.2-draft' &&
    taxConfig.status === 'DRAFT_UNVERIFIED' && taxConfig.sectors.length === 6 && taxConfig.brackets.length === 4,
  'Tax coverage did not come from the validated BA v2 backend config');
  const sectorTable = page.getByRole('table', { name: 'Sáu nhóm ngành trong phạm vi trình bày' });
  for (const sector of taxConfig.sectors) {
    const row = await sectorTable.getByRole('row').filter({ hasText: sector.code }).innerText();
    ensure(row.includes(sector.label) && row.includes(`${(sector.vat_rate * 100).toLocaleString('vi-VN')}%`) &&
      row.includes(`${(sector.pit_ratio * 100).toLocaleString('vi-VN')}%`) && row.includes('Backend nhận ngành'),
    'Displayed industry data does not match backend config: ' + JSON.stringify(sector));
  }
  const bracketTable = page.getByRole('table', { name: 'Khung doanh thu năm · cấu hình BA' });
  for (const bracket of taxConfig.brackets) {
    const row = await bracketTable.getByRole('row').filter({ hasText: bracket.code }).innerText();
    const range = bracket.revenue_max_vnd == null
      ? `> ${vnd(bracket.revenue_min_vnd)}`
      : bracket.revenue_min_vnd === 0 && bracket.revenue_min_inclusive
        ? `≤ ${vnd(bracket.revenue_max_vnd)}`
        : `${bracket.revenue_min_inclusive ? '≥' : '>'} ${vnd(bracket.revenue_min_vnd)} · ${bracket.revenue_max_inclusive ? '≤' : '<'} ${vnd(bracket.revenue_max_vnd)}`;
    ensure(row.includes(range), 'Displayed bracket boundaries do not match backend config: ' + JSON.stringify(bracket));
  }
  ensure(!(await page.getByText(/Chưa có ngưỡng được cấu hình/).count()), 'Tax screen still claims configured brackets are missing');
  const [pdf, pdfDownload] = await Promise.all([
    page.waitForResponse(response => response.url().includes('/tax/return-draft?format=pdf') && response.request().method() === 'GET'),
    page.waitForEvent('download'),
    page.getByRole('link', { name: 'Tải bản nháp PDF' }).click(),
  ]);
  ensure(pdf.status() === 200 && pdf.headers()['content-type']?.includes('application/pdf') &&
    await pdfDownload.failure() === null && pdfDownload.suggestedFilename().endsWith('.pdf'), 'PDF draft download failed');
  const [xlsx, xlsxDownload] = await Promise.all([
    page.waitForResponse(response => response.url().includes('/tax/return-draft?format=xlsx') && response.request().method() === 'GET'),
    page.waitForEvent('download'),
    page.getByRole('link', { name: 'Tải bản nháp XLSX' }).click(),
  ]);
  ensure(xlsx.status() === 200 && xlsx.headers()['content-type']?.includes('spreadsheetml') &&
    await xlsxDownload.failure() === null && xlsxDownload.suggestedFilename().endsWith('.xlsx'), 'XLSX draft download failed');
  const [csv, csvDownload] = await Promise.all([
    page.waitForResponse(response => response.url().includes('/tax/return-draft?format=csv') && response.request().method() === 'GET'),
    page.waitForEvent('download'),
    page.getByRole('link', { name: 'Tải bản nháp CSV' }).click(),
  ]);
  ensure(csv.status() === 200 && csv.headers()['content-type']?.includes('text/csv') &&
    await csvDownload.failure() === null && csvDownload.suggestedFilename().endsWith('.csv'), 'CSV draft download failed');
  const taxTable = page.getByRole('table', { name: 'Bảng tính thuế dự thảo' });
  const taxCells = await taxTable.locator('tbody').innerText();
  for (const line of all.state.tax_demo.confirmation.calculation.lines) {
    ensure(taxCells.includes(line.sector_code) && taxCells.includes(vnd(line.vat_vnd)) && taxCells.includes(vnd(line.pit_vnd)),
      'Displayed tax draft does not match API: ' + JSON.stringify(line));
  }
  for (const code of ['GOODS_DISTRIBUTION','SERVICE','PRODUCTION_TRANSPORT','RENTAL_AGENT','DIGITAL_CONTENT','OTHER']) {
    await sectorTable.getByText(code).waitFor();
  }
  for (const code of ['B0','B1','B2','B3']) {
    await bracketTable.getByText(code).waitFor();
  }
  await capture('07-tax-scope', true);
  await view('overview');
  await page.locator('.metric-value').getByText('150.000 ₫').waitFor();
  await capture('01-dashboard');
  await page.setViewportSize({ width: 390, height: 844 });
  ensure(await page.evaluate(() => document.documentElement.scrollWidth === window.innerWidth), 'Mobile page overflows horizontally');
  await capture('05-mobile');
  await page.setViewportSize({ width: 1440, height: 1000 });
  await view('sales');
  await page.getByLabel('Cửa hàng mô phỏng').selectOption('grocery');
  await page.getByLabel('Nhóm ngành').selectOption('GOODS_DISTRIBUTION');
  await page.getByLabel('Tổng giao dịch VNĐ').fill('150000');
  await page.getByLabel('Tiền mặt VNĐ').fill('0');
  await page.getByLabel('Chuyển khoản VNĐ').fill('150000');
  const beforeLockedSale = await (await page.request.get(origin + '/state?household=demo-a')).json();
  const [lockedSaleResponse] = await Promise.all([
    page.waitForResponse(response => new URL(response.url()).pathname === '/action/sale'),
    page.getByRole('button', { name: 'Tạo giao dịch mẫu', exact: true }).click(),
  ]);
  const lockedSale = await lockedSaleResponse.json();
  ensure(lockedSaleResponse.status() === 409 && lockedSale.code === 'PERIOD_LOCKED' &&
    /kỳ thuế demo đã chốt/i.test(lockedSale.error), 'Locked-period write did not return an actionable conflict: ' +
      JSON.stringify({ status: lockedSaleResponse.status(), body: lockedSale }));
  await page.locator('#feedback[data-kind=error]').filter({ hasText: 'Kỳ thuế demo đã chốt' }).waitFor();
  const afterLockedSale = await (await page.request.get(origin + '/state?household=demo-a')).json();
  ensure(afterLockedSale.totals.entry_count === beforeLockedSale.totals.entry_count &&
    afterLockedSale.totals.revenue_vnd === beforeLockedSale.totals.revenue_vnd, 'Locked sale changed PostgreSQL Ledger');
  await capture('10-locked-period-sale');
  const clean = await act('reset');
  ensure(clean.state.totals.entry_count === 0, 'Reset on the sales screen did not create a clean PostgreSQL session');
  await view('security');
  await page.getByRole('heading', { name: 'Nghiệm thu 0/12', exact: true }).waitFor();
  await page.getByText('Mỗi nút tạo schema PostgreSQL mới riêng. PASS chỉ xác nhận schema đó, không xác nhận phiên demo đang mở.').waitFor();
  await view('sales');
  await page.getByLabel('Cửa hàng mô phỏng').selectOption('grocery');
  await page.getByLabel('Tổng giao dịch VNĐ').fill('130000');
  await page.getByLabel('Tiền mặt VNĐ').fill('50000');
  await page.getByLabel('Chuyển khoản VNĐ').fill('80000');
  const fullRefundSale = await act('sale');
  await page.getByLabel('Giao dịch đã tạo').selectOption(fullRefundSale.result.sale_id);
  await page.getByLabel('Số tiền hoàn VNĐ').fill('130000');
  const fullRefund = await act('refund');
  ensure(fullRefund.result.refunded_vnd === 130000 &&
    fullRefund.result.totals.revenue_vnd === clean.state.totals.revenue_vnd, 'Full refund did not restore net revenue');
  const payout = fullRefund.state.ledger.filter(row => row.ref_type === 'SALE_REFUND_PAYMENT' && row.ref_id === fullRefund.result.refund_id);
  ensure(payout.some(row => row.type === 'CASH' && row.amount_vnd === -50000) &&
    payout.some(row => row.type === 'BANK' && row.amount_vnd === -80000), 'Full refund did not reverse both payment amounts');
  const sectorPaymentCases = [
    ['GOODS_DISTRIBUTION', 10000, 0], ['SERVICE', 0, 10000], ['PRODUCTION_TRANSPORT', 4000, 6000],
    ['RENTAL_AGENT', 5000, 5000], ['DIGITAL_CONTENT', 0, 10000], ['OTHER', 10000, 0],
  ];
  for (const [sector, cash, transfer] of sectorPaymentCases) {
    await page.getByLabel('Nhóm ngành').selectOption(sector);
    await page.getByLabel('Tổng giao dịch VNĐ').fill('10000');
    await page.getByLabel('Tiền mặt VNĐ').fill(String(cash));
    ensure(Number(await page.getByLabel('Chuyển khoản VNĐ').inputValue()) === transfer,
      `Payment split did not balance for ${sector}`);
    const posted = await act('sale');
    const saleRow = posted.state.sales.find(row => row.id === posted.result.sale_id);
    const rows = posted.state.ledger.filter(row => row.ref_id === posted.result.sale_id);
    ensure(saleRow?.sector_code === sector && saleRow.payments.reduce((sum, payment) => sum + payment.amount_vnd, 0) === 10000,
      `Ledger API did not persist ${sector} sale with its payment payload`);
    ensure(rows.some(row => row.type === 'REVENUE' && row.category === sector && row.amount_vnd === 10000) &&
      rows.reduce((sum, row) => sum + (row.type === 'CASH' || row.type === 'BANK' ? row.amount_vnd : 0), 0) === 10000,
    `PostgreSQL Ledger entries did not balance for ${sector}`);
  }
  const sectorSales = await act('reset');
  ensure(sectorSales.state.totals.entry_count === 0, 'Six-sector/payment check did not reset before the exact-sale case');
  await view('sales');
  await page.getByLabel('Cửa hàng mô phỏng').selectOption('grocery');
  await page.getByLabel('Nhóm ngành').selectOption('GOODS_DISTRIBUTION');
  await page.getByLabel('Tổng giao dịch VNĐ').fill('150000');
  await page.getByLabel('Tiền mặt VNĐ').fill('0');
  await page.getByLabel('Chuyển khoản VNĐ').fill('150000');
  const exactSale = await act('sale');
  ensure(exactSale.result.amount_vnd === 150000 && exactSale.state.totals.revenue_vnd === 150000 &&
    exactSale.state.sales.filter(row => row.id === exactSale.result.sale_id).length === 1 &&
    exactSale.state.sales.find(row => row.id === exactSale.result.sale_id).payments.some(payment =>
      payment.method === 'QR_TRANSFER' && payment.amount_vnd === 150000), 'Exact QR-only sale did not persist once in PostgreSQL');
  const exactDuplicate = await act('duplicate');
  ensure(exactDuplicate.result.duplicate && exactDuplicate.state.totals.revenue_vnd === 150000 &&
    exactDuplicate.state.totals.entry_count === exactSale.state.totals.entry_count, 'Exact sale retry created a duplicate ledger posting');
  await capture('11-sales-150k-transfer', true);
  await view('tax');
  const newHouseholdName = 'E2E hộ mới ' + Date.now();
  const [createdHouseholdResponse] = await Promise.all([
    page.waitForResponse(response => new URL(response.url()).pathname === '/households' && response.request().method() === 'POST'),
    page.getByLabel('Tên hộ mới').fill(newHouseholdName).then(() => page.getByRole('button', { name: 'Thêm hộ' }).click()),
  ]);
  ensure(createdHouseholdResponse.status() === 201, 'Household creation did not return HTTP 201');
  const createdHousehold = (await createdHouseholdResponse.json()).household;
  await page.waitForFunction(id => document.querySelector('select[name="household"]')?.value === id, createdHousehold.id);
  ensure(createdHousehold.name === newHouseholdName &&
    await page.getByLabel('Hộ đang xem').inputValue() === createdHousehold.id,
  'Created household was not selected in the UI: ' + JSON.stringify({ createdHousehold, newHouseholdName }));
  const emptyHousehold = await (await page.request.get(origin + '/state?household=' + encodeURIComponent(createdHousehold.id))).json();
  ensure(emptyHousehold.totals.entry_count === 0 && emptyHousehold.totals.revenue_vnd === 0,
    'New household inherited another household Ledger data');
  await Promise.all([
    page.waitForResponse(response => response.url().includes('household=demo-a') && response.url().includes('/state')),
    page.getByLabel('Hộ đang xem').selectOption('demo-a'),
  ]);
  await Promise.all([
    page.waitForResponse(response => response.url().includes('household=' + encodeURIComponent(createdHousehold.id)) && response.url().includes('/state')),
    page.getByLabel('Hộ đang xem').selectOption(createdHousehold.id),
  ]);
  ensure(await page.getByLabel('Hộ đang xem').inputValue() === createdHousehold.id &&
    !(await page.getByText('150.000 ₫').count()), 'Switching households leaked demo-a sale into the new household UI');
  await Promise.all([
    page.waitForResponse(response => response.url().includes('household=demo-a') && response.url().includes('/state')),
    page.getByLabel('Hộ đang xem').selectOption('demo-a'),
  ]);
  await view('overview');
  await page.locator('.metric-value').getByText('150.000 ₫').waitFor();
  const expectedRejections = issues.filter(issue => issue === '422 ' + origin + '/action/sale?household=demo-a');
  const expectedLockedRejections = issues.filter(issue => issue === '409 ' + origin + '/action/sale?household=demo-a');
  const unexpectedIssues = issues.filter(issue => !expectedRejections.includes(issue) && !expectedLockedRejections.includes(issue));
  const unexpectedErrors = errors.filter(message => !/responded with a status of (?:409|422) \(/.test(message));
  ensure(expectedRejections.length === 1 && expectedLockedRejections.length === 1 && unexpectedErrors.length === 0 && unexpectedIssues.length === 0,
    'Browser errors: ' + JSON.stringify({ errors, issues }));
  return { outcome: 'PASS', actions, routes: 17, acceptance: '12/12 on isolated PostgreSQL schemas',
    exactSale: '150000 VND, 0 cash, 150000 QR transfer, persisted once and retry deduplicated',
    sixSectors: 'all six sector codes posted to PostgreSQL with cash-only, transfer-only and split-payment cases',
    householdIsolation: 'new household created, selected, empty, and switched without inheriting demo-a ledger',
    lockedPeriod: '409 PERIOD_LOCKED, no Ledger change', taxDemo: 'confirm/alerts/reminders/PDF/XLSX/CSV PASS',
    fullRefund: '130000 VND through Ledger demo, split payout 50000 CASH / 80000 BANK',
    expectedRejections, expectedLockedRejections, errors: unexpectedErrors, issues: unexpectedIssues, totals: all.result.totals,
    revisions: [all.result.source_revision, all.result.current_revision] };
}
