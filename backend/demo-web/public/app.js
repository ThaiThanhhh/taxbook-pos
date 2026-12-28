const icons = {
  overview: 'M3 3h7v7H3zm11 0h7v7h-7zM3 14h7v7H3zm11 0h7v7h-7z',
  sales: 'M4 17l6-6 4 4 6-9m-6 0h6v6',
  ledger: 'M5 4h14v16H5zM9 8h6m-6 4h6m-6 4h4',
  expense: 'M5 4h14v16l-3-2-4 2-4-2-3 2zm4 5h6m-6 4h6',
  ocr: 'M8 4H4v4m12-4h4v4m0 8v4h-4M4 16v4h4m0-11h8m-8 4h8m-8 4h5',
  bank: 'M3 9l9-5 9 5v2H3zM5 19h14M7 12v5m5-5v5m5-5v5',
  summary: 'M4 4v16h16M8 16v-4m5 4V8m5 8V5',
  reports: 'M4 5h16M4 12h16M4 19h16M8 3v18m8-18v18',
  tax: 'M6 3h9l4 4v14H6zM14 3v5h5M9 12h7m-7 4h7',
  security: 'M12 3l7 3v6c0 4-3 7-7 9-4-2-7-5-7-9V6zM9 12l2 2 4-4',
  auto: 'M8 5l11 7-11 7z',
};

const views = {
  overview: { title: 'Tổng quan', subtitle: 'Hộ A · Kỳ demo tháng 10/2026', actions: ['run'] },
  sales: { title: 'Doanh thu bán hàng', subtitle: 'Fixture Sales ghi sổ cùng transaction. Hoàn tiền ghi điều chỉnh âm; hủy giao dịch tạo reversal.', actions: ['sale', 'duplicate', 'rollback', 'refund', 'cancel', 'reset'] },
  ledger: { title: 'Sổ thu chi', subtitle: 'Bút toán đã ghi trong kỳ demo của hộ A', actions: [] },
  expense: { title: 'Quản lý chi phí', subtitle: 'Khoản chi thủ công 20.000 VNĐ được ghi sổ ngay.', actions: ['expense'] },
  ocr: { title: 'Xác nhận OCR', subtitle: 'Dữ liệu OCR mẫu 30.000 VNĐ chỉ vào sổ sau khi xác nhận.', actions: ['ocr', 'confirm'] },
  bank: { title: 'Đối soát ngân hàng', subtitle: 'Nhập demo-bank.csv rồi xác nhận gợi ý có số tiền và ngày phù hợp.', actions: ['import', 'upload', 'match', 'unmatch', 'locked'] },
  summary: { title: 'Tổng hợp theo kỳ', subtitle: 'Doanh thu và chi phí từ bút toán đã ghi. Không cộng lại CASH/BANK.', actions: [] },
  reports: { title: 'Báo cáo hoạt động', subtitle: 'Daily Profit, Top Products và Cashflow qua backend demo.', actions: ['reports'] },
  tax: { title: 'Snapshot kỳ thuế', subtitle: 'Fixture thử nghiệm tháng 10/2026. Không phải kết quả khai thuế chính thức.', actions: ['snapshot', 'reload', 'edit', 'check', 'taxconfirm', 'taxalerts', 'taxreminder'] },
  security: { title: 'Bảo mật và kiểm thử', subtitle: 'JWT, phạm vi hộ kinh doanh, transaction và migration', actions: ['security', 'isolation', 'concurrent', 'rollback', 'locked', 'migration'] },
  auto: { title: 'Kịch bản tự động', subtitle: 'Chạy các bước trên schema sạch và xem kết quả thực tế.', actions: ['run', 'reset'] },
};

const labels = {
  sale: 'Tạo giao dịch mẫu', duplicate: 'Thử gửi trùng giao dịch', rollback: 'Thử rollback', refund: 'Hoàn tiền thử nghiệm', cancel: 'Hủy giao dịch',
  summary: 'Tổng hợp Ledger', expense: 'Thêm chi phí', ocr: 'Tạo bản nháp OCR', confirm: 'Xác nhận OCR', import: 'Nhập CSV',
  upload: 'Tải CSV đã chọn', unmatch: 'Bỏ đối soát', match: 'Xác nhận đối soát', snapshot: 'Tạo snapshot', reload: 'Đọc lại bằng kết nối mới', edit: 'Thay đổi dữ liệu',
  check: 'Kiểm tra snapshot', isolation: 'Kiểm tra cách ly dữ liệu', concurrent: 'Thử ghi đồng thời',
  locked: 'Thử kỳ đã khóa', security: 'Chạy kiểm tra bảo mật', migration: 'Kiểm tra migration',
  run: 'Chạy toàn bộ demo', reset: 'Khôi phục dữ liệu demo',
  taxconfirm: 'Xác nhận kỳ demo', taxalerts: 'Tạo cảnh báo demo', taxreminder: 'Tạo nhắc hạn demo', reports: 'Tải báo cáo từ backend',
};

const $ = id => document.getElementById(id);
const amountFormat = new Intl.NumberFormat('vi-VN');
const value = number => number == null ? '—' : amountFormat.format(number);
const money = number => number == null ? '—' : `${value(number)} ₫`;
const items = collection => Array.isArray(collection) ? collection : collection?.items ?? [];
const dateRange = { from: '2026-10-01', to: '2026-10-31' };
let range = { ...dateRange };
let rangeState = null;
let state = null;
let busy = true;
let active = 'overview';
let household = 'demo-a';
let ledgerQuery = {};
let filteredLedger = null;
let summaryMode = 'range';
const acceptance = [
  ['Tạo và hủy giao dịch', 'Sổ giữ bút toán gốc và reversal'],
  ['Chống ghi trùng', 'Tổng tiền và số bút toán giữ nguyên'],
  ['Xem và lọc sổ thu chi', 'GET /ledger khớp dòng PostgreSQL'],
  ['Thêm chi phí tay', 'Số tiền nhập được ghi vào Ledger'],
  ['Xác nhận OCR', 'Chỉ ghi sổ sau confirm, replay không ghi trùng'],
  ['CSV và đối soát', 'Nhập 1, lặp 0, xác nhận và bỏ khớp'],
  ['Tổng hợp Ledger', 'Ngày/tháng/khoảng đúng và bỏ CASH/BANK'],
  ['Snapshot DRAFT', 'Cùng ID khi chạy lại, đọc PostgreSQL bằng pool mới'],
  ['Fresh → Stale', 'Đổi note, giữ tiền, revision tăng'],
  ['Hai hộ demo', 'Truy cập chéo 404; A stale, B fresh'],
  ['Chạy toàn bộ demo', '150.000 ₫, 50.000 ₫, 5 bút toán'],
  ['Hoàn tiền một phần', 'Ghi điều chỉnh âm và giữ bút toán gốc'],
].map(([name, expected]) => ({ name, expected, status: 'Chưa kiểm tra' }));

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function icon(name) {
  const namespace = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(namespace, 'svg');
  const path = document.createElementNS(namespace, 'path');
  for (const [key, val] of Object.entries({ viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.6', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) {
    svg.setAttribute(key, val);
  }
  path.setAttribute('d', icons[name]);
  svg.append(path);
  return svg;
}

function card(title, ...body) {
  const panel = element('section', null, 'card');
  panel.append(element('h2', title), ...body);
  return panel;
}

function table(title, columns, rows, empty = 'Chưa có dữ liệu. Hãy chạy thao tác trên trang này hoặc chạy toàn bộ demo.') {
  if (!rows.length) return card(title, element('p', empty, 'empty'));
  const wrapper = element('div', null, 'table-wrap');
  wrapper.tabIndex = 0;
  wrapper.setAttribute('role', 'region');
  wrapper.setAttribute('aria-label', title);
  const grid = element('table');
  grid.append(element('caption', title));
  const header = grid.createTHead().insertRow();
  for (const column of columns) {
    const cell = element('th', column);
    cell.scope = 'col';
    header.append(cell);
  }
  const body = grid.createTBody();
  for (const row of rows) {
    const line = body.insertRow();
    for (const entry of row) {
      const cell = line.insertCell();
      if (entry instanceof Node) cell.append(entry);
      else cell.textContent = entry ?? '—';
    }
  }
  wrapper.append(grid);
  return card(title, wrapper);
}

function metrics(totals) {
  const group = element('div', null, 'metrics');
  for (const [label, displayed, name, tone] of [
    ['Doanh thu', money(totals?.revenue_vnd), 'sales', ''], ['Chi phí', money(totals?.expense_vnd), 'expense', 'tone-expense'],
    ['Bút toán thu chi', value(totals?.entry_count), 'ledger', 'tone-count'],
  ]) {
    const item = element('section', null, 'card metric');
    const pictogram = element('span', null, `metric-icon ${tone}`);
    pictogram.append(icon(name));
    item.append(pictogram, element('span', label, 'metric-label'), element('strong', displayed, 'metric-value'));
    group.append(item);
  }
  return group;
}

function chart(totals) {
  const panel = card('So sánh doanh thu và chi phí');
  panel.classList.add('chart');
  const peak = Math.max(Math.abs(totals?.revenue_vnd ?? 0), Math.abs(totals?.expense_vnd ?? 0), 1);
  for (const [label, number, tone] of [['Doanh thu', totals?.revenue_vnd, 'revenue'], ['Chi phí', totals?.expense_vnd, 'expense']]) {
    const row = element('div', null, 'chart-row');
    const track = element('div', null, 'chart-track');
    const bar = element('div', null, `chart-bar ${tone}`);
    track.setAttribute('aria-hidden', 'true');
    bar.style.inlineSize = `${100 * Math.abs(number ?? 0) / peak}%`;
    track.append(bar);
    row.append(element('span', label), track, element('strong', money(number), 'chart-value'));
    panel.append(row);
  }
  return panel;
}

function details(title, pairs) {
  const list = element('dl', null, 'definition');
  for (const [key, val] of pairs) {
    const row = element('div');
    const description = element('dd');
    if (val instanceof Node) description.append(val);
    else description.textContent = val ?? '—';
    row.append(element('dt', key), description);
    list.append(row);
  }
  return card(title, list);
}

const ledgerType = { REVENUE: 'Doanh thu', EXPENSE: 'Chi phí', BANK: 'Ngân hàng', CASH: 'Tiền mặt' };
const demoIndustries = [
  ['GOODS_DISTRIBUTION', 'Phân phối hàng hóa', true],
  ['SERVICE', 'Dịch vụ', true],
  ['PRODUCTION_TRANSPORT', 'Sản xuất, vận tải', true],
  ['RENTAL_AGENT', 'Cho thuê, đại lý', true],
  ['DIGITAL_CONTENT', 'Nội dung số', true],
  ['OTHER', 'Ngành khác', true],
];
const demoShopNames = { grocery: 'Tạp hóa Hoa Mai', rice: 'Quán cơm Bếp Nhà', repair: 'Tiệm sửa xe Minh Phát' };
const numeric = number => element('div', money(number), 'numeric');
const tag = (label, tone = '') => element('span', label, `tag ${tone}`);

function ledgerTable(title, ledger) {
  return table(title, ['Ngày', 'Loại', 'Tham chiếu', 'Số tiền', 'Ghi chú'], ledger.map(row => [
    row.entry_date, tag(ledgerType[row.type] ?? row.type, row.type === 'REVENUE' ? 'success' : ''),
    element('code', row.ref_id ?? '—'), numeric(row.amount_vnd), ledgerNote(row.note),
  ]));
}

function ledgerNote(note) {
  if (!note) return '—';
  const node = element('span', note, 'ledger-note');
  node.title = note;
  return node;
}

function expenseCard(title, record) {
  if (!record) return card(title, element('p', 'Chưa tạo khoản chi.', 'empty'));
  return details(title, [
    ['Mã khoản chi', record.id], ['Số tiền', money(record.amount_vnd)],
    ['Trạng thái', record.confirmed ? tag('Đã ghi sổ', 'success') : tag('Chờ xác nhận', 'warning')],
  ]);
}

function eventTable(title, events) {
  return table(title, ['Thao tác', 'Kết quả'], events.map(event => [labels[event.action] ?? event.action,
    element('code', JSON.stringify(event.result ?? null))]), 'Chưa có thao tác kiểm thử trong phiên demo.');
}

function bankTable(bank) {
  return table('Sao kê và gợi ý khớp', ['Ngày', 'Nội dung', 'Số tiền', 'Trạng thái', 'Bút toán khớp / gợi ý'], bank.map(row => [
    row.txn_date, row.description, numeric(row.amount_vnd), row.status === 'MATCHED' ? tag('Đã đối soát', 'success') : tag('Chờ đối soát', 'warning'),
    element('code', row.matched_ledger_id ?? row.suggested_ledger_id ?? '—'),
  ]));
}

function snapshotCard(snapshot) {
  if (!snapshot) return card('Snapshot đã lưu', element('p', 'Chưa tạo snapshot kỳ thuế.', 'empty'));
  const freshness = typeof snapshot.stale !== 'boolean' ? 'Chưa kiểm tra' : snapshot.stale ? 'Đã lỗi thời · Stale' : 'Còn mới · Fresh';
  return details('Snapshot đã lưu', [
    ['Mã snapshot', snapshot.id], ['Kỳ dữ liệu', snapshot.from + ' → ' + snapshot.to], ['Trạng thái', tag(snapshot.status)],
    ['Độ mới', tag(freshness, snapshot.stale ? 'warning' : 'success')], ['Revision đã lưu', snapshot.source_revision],
    ['Revision hiện tại', snapshot.current_source_revision], ['Lý do', snapshot.stale_reasons?.join(', ') || '—'],
    ['Doanh thu snapshot', money(snapshot.totals?.revenue_vnd)], ['Chi phí snapshot', money(snapshot.totals?.expense_vnd)],
    ['Kết quả thuế', snapshot.tax_result == null ? 'Chưa tính' : JSON.stringify(snapshot.tax_result)],
  ]);
}

function taxDemoCard(demo) {
  const panel = card('Tax API sandbox · không chính thức',
    element('p', 'Tham số fixture chưa được BA duyệt. Xác nhận, cảnh báo và reminder chỉ lưu bản demo; không gửi thông báo.', 'muted'));
  panel.append(details('Kết quả Tax demo', [
    ['Parameter version', demo?.parameter?.version ?? 'Chưa tạo'],
    ['Confirmation', demo?.confirmation?.status ?? 'Chưa xác nhận'],
    ['Official', String(demo?.confirmation?.official ?? false)],
    ['Tax demo result', demo?.confirmation?.calculation ? JSON.stringify(demo.confirmation.calculation) : 'Chưa có'],
  ]));
  const draftFiling = demo?.reminder_plan?.schedules?.[0];
  panel.append(details('Lịch BA v2 · bản nháp', [
    ['Phiên bản chính sách', demo?.reminder_plan?.policy_version ?? demo?.alerts?.policy_version ?? 'Chưa chạy'],
    ['Doanh thu lũy kế năm', demo?.alerts?.revenue_vnd == null ? 'Chưa đọc' : money(Number(demo.alerts.revenue_vnd))],
    ['Khung doanh thu', demo?.reminder_plan?.bracket_code ?? 'Chưa xác định'],
    ['Hạn kê khai dự thảo', draftFiling?.due_on ?? 'Chưa tạo'],
    ['Nhắc trước', draftFiling?.days_before?.map(day => `${day} ngày`).join(', ') ?? 'Chưa tạo'],
    ['Thông báo gửi thật', 'Không · delivered=false'],
  ]));
  const links = element('div', null, 'actions');
  for (const format of ['pdf','xlsx','csv']) {
    const link = element('a', `Tải bản nháp ${format.toUpperCase()}`);
    link.href = `/tax/return-draft?format=${format}&household=${encodeURIComponent(household)}`;
    link.className = 'button';
    if (!demo?.confirmation) link.setAttribute('aria-disabled', 'true');
    links.append(link);
  }
  panel.append(links);
  panel.append(table('Cảnh báo ngưỡng demo', ['Mức', 'Doanh thu', 'Ngưỡng', 'Đã gửi'], items(demo?.alerts).map(row => [
    row.alert_level, money(Number(row.revenue_vnd)), money(Number(row.threshold_vnd)), String(row.delivered),
  ]), 'Chưa tạo cảnh báo fixture.'));
  panel.append(table('Lịch sử cảnh báo', ['Sự kiện', 'Trạng thái', 'Doanh thu'], items(demo?.alert_history).map(row => [
    row.action, row.status, money(Number(row.revenue_vnd)),
  ]), 'Chưa có thay đổi trạng thái cảnh báo.'));
  panel.append(table('Reminder demo', ['Kỳ', 'Hạn', 'Nhắc từ ngày', 'Múi giờ', 'Đã gửi'], items(demo?.reminders).map(row => [
    row.period_label, row.due_on, row.remind_on, row.timezone, String(row.delivered),
  ]), 'Chưa tạo lịch nhắc fixture.'));
  panel.append(table('Bảng tính thuế dự thảo', ['Ngành', 'Thuế GTGT', 'Thuế TNCN', 'Chế độ'],
    items(demo?.confirmation?.calculation?.lines).map(line => [line.sector_code, money(line.vat_vnd), money(line.pit_vnd), 'DEMO · official=false']),
    'Chạy “Xác nhận kỳ demo” để gọi API sandbox và tạo bảng tính minh họa. Dữ liệu này không phải kết quả khai thuế.'));
  return panel;
}

function taxCoverageCard(config) {
  if (!config) return card('Phạm vi cấu hình thuế demo', element('p', 'Chưa đọc được cấu hình BA v2 từ backend.', 'error'));
  const percent = rate => rate == null ? 'Chưa cấu hình' : `${(Number(rate) * 100).toLocaleString('vi-VN')}%`;
  const industryRows = items(config.sectors).map(row => [
    element('code', row.code), row.label, percent(row.vat_rate), percent(row.pit_ratio), tag('Backend nhận ngành', 'success'),
  ]);
  const industries = table('Sáu nhóm ngành trong phạm vi trình bày', ['Mã ngành', 'Tên nhóm', 'GTGT', 'TNCN tỷ lệ', 'Trạng thái'], industryRows);
  const bracketRows = items(config.brackets).map(row => {
    const range = row.revenue_max_vnd == null
      ? `> ${money(row.revenue_min_vnd)}`
      : row.revenue_min_vnd === 0 && row.revenue_min_inclusive
        ? `≤ ${money(row.revenue_max_vnd)}`
        : `${row.revenue_min_inclusive ? '≥' : '>'} ${money(row.revenue_min_vnd)} · ${row.revenue_max_inclusive ? '≤' : '<'} ${money(row.revenue_max_vnd)}`;
    const vat = row.vat_formula?.method === 'NONE' ? 'Không áp dụng' : 'Theo tỷ lệ ngành';
    const pit = row.pit_formula?.method === 'NONE' ? 'Không áp dụng'
      : row.pit_formula?.method === 'CHOICE' ? 'Tỷ lệ hoặc thu nhập'
        : 'Theo thu nhập';
    return [element('code', row.code), range, vat, pit, row.filing_period];
  });
  const bands = table('Khung doanh thu năm · cấu hình BA', ['Mã khung', 'Doanh thu năm', 'GTGT', 'TNCN', 'Kỳ khai'], bracketRows);
  const note = element('p', `Nguồn: tax/tax-params.2026.3-draft.json · schema ${config.schema_version} · ${config.version} · ${config.status}. Thông tin ngành và khung được đọc từ backend. Tính toán sandbox vẫn là BẢN NHÁP, official=false.`, 'muted');
  return card('Phạm vi cấu hình thuế demo', industries, bands, note);
}

function control(name, label, type, initial, choices = []) {
  const wrapper = element('label', label);
  const input = element(type === 'select' ? 'select' : 'input');
  input.name = name;
  if (type === 'select') {
    for (const [key, text, disabled] of choices) {
      const option = element('option', text);
      option.value = key;
      option.disabled = Boolean(disabled);
      input.append(option);
    }
  } else input.type = type;
  if (type !== 'file') input.value = initial;
  input.disabled = busy;
  wrapper.append(input);
  return wrapper;
}
function inputForm(title, ...controls) {
  const form = element('form', null, 'filters');
  form.id = 'demo-input';
  form.addEventListener('submit', event => event.preventDefault());
  form.append(...controls);
  return card(title, form);
}
function householdChooser() {
  const manager = element('div', null, 'household-manager');
  const field = control('household', 'Hộ đang xem', 'select', household,
    (state?.households ?? [{ id: 'demo-a', name: 'Hộ A' }, { id: 'demo-b', name: 'Hộ B' }]).map(item => [item.id, item.name]));
  field.querySelector('select').addEventListener('change', event => {
    if (busy) return;
    household = event.target.value;
    state = null;
    rangeState = null;
    ledgerQuery = {};
    filteredLedger = null;
    void request('/state');
  });
  const form = element('form', null, 'household-create');
  const nameLabel = element('label', 'Tên hộ mới');
  const nameInput = element('input');
  Object.assign(nameInput, { name: 'name', type: 'text', minLength: 2, maxLength: 80, required: true,
    placeholder: 'Ví dụ: Tạp hóa Hoa Mai', disabled: busy });
  nameLabel.append(nameInput);
  const submit = element('button', 'Thêm hộ');
  submit.type = 'submit';
  submit.className = 'primary';
  submit.disabled = busy;
  form.append(nameLabel, submit);
  form.addEventListener('submit', event => {
    event.preventDefault();
    void addHousehold(nameInput.value);
  });
  const note = element('p', 'Hộ mới được lưu trong phiên demo hiện tại. Thao tác dữ liệu mẫu chỉ áp dụng cho Hộ A/B.', 'muted household-note');
  manager.append(field, form, note);
  return manager;
}

async function addHousehold(name) {
  if (busy) return;
  busy = true;
  render();
  feedback('Đang tạo hộ kinh doanh…');
  try {
    const response = await fetch('/households', { method: 'POST',
      headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name }) });
    const payload = await response.json();
    if (!response.ok) throw new Error(payload.error || `Tạo hộ thất bại (HTTP ${response.status})`);
    household = payload.household.id;
    state = null;
    rangeState = null;
    ledgerQuery = {};
    filteredLedger = null;
    busy = false;
    await request('/state');
    feedback(`Đã thêm ${payload.household.name}. Hộ đang được chọn và dữ liệu được cô lập riêng.`);
  } catch (error) {
    busy = false;
    render();
    feedback(error.message, 'error');
  }
}
function ledgerFilters() {
  const form = element('form', null, 'filters');
  form.append(control('ledgerFrom','Từ ngày','date',ledgerQuery.ledgerFrom || ''),
    control('ledgerTo','Đến ngày','date',ledgerQuery.ledgerTo || ''),
    control('book','Loại bút toán','select',ledgerQuery.book || '',
      [['','Tất cả'],['REVENUE','Doanh thu'],['EXPENSE','Chi phí'],['CASH','Tiền mặt'],['BANK','Ngân hàng']]));
  const submit = element('button', 'Lọc sổ');
  submit.disabled = busy;
  form.append(submit);
  form.addEventListener('submit', event => {
    event.preventDefault();
    ledgerQuery = Object.fromEntries(new FormData(form));
    void request('/state?' + new URLSearchParams(ledgerQuery), 'GET', 'ledger');
  });
  return card('Lọc bút toán', form);
}

function filters() {
  const form = element('form', null, 'filters');
  for (const [name, label] of [['from', 'Từ ngày'], ['to', 'Đến ngày']]) {
    const wrapper = element('label', label);
    const input = element('input');
    Object.assign(input, { type: 'date', name, required: true, value: range[name], disabled: busy });
    wrapper.append(input);
    form.append(wrapper);
  }
  form.prepend(control('mode', 'Kiểu tổng hợp', 'select', summaryMode,
    [['range','Khoảng thời gian'],['day','Theo ngày'],['month','Theo tháng']]));
  const apply = element('button', 'Áp dụng');
  apply.disabled = busy;
  form.append(apply);
  form.addEventListener('submit', event => {
    event.preventDefault();
    const selection = Object.fromEntries(new FormData(form));
    if (selection.from > selection.to) return feedback('Ngày kết thúc phải từ ngày bắt đầu trở đi.', 'error');
    summaryMode = selection.mode;
    delete selection.mode;
    range = selection;
    void request(`/state?${new URLSearchParams(selection)}`, 'GET', true);
  });
  return card('Khoảng thời gian', form);
}

function summaryTable(title, values) {
  return table(title, ['Kỳ', 'Doanh thu', 'Chi phí', 'Bút toán'], items(values).map(row => [row.bucket, numeric(row.revenue_vnd), numeric(row.expense_vnd), value(row.entry_count)]),
    'Không có bút toán thu chi trong khoảng thời gian này.');
}

function setView() {
  const hash = location.hash.slice(1);
  if (hash === 'main') return;
  active = Object.hasOwn(views, hash) ? hash : 'overview';
  $('mobile-menu').setAttribute('aria-expanded', 'false');
  $('feedback').hidden = true;
  render();
}

function overview(totals, ledger) {
  const rail = element('div', null, 'overview-rail');
  rail.append(chart(totals), $('inspector'));
  return [metrics(totals), rail, ledgerTable('Lịch sử giao dịch', ledger)];
}

function acceptancePanel() {
  const passed = acceptance.filter(test => test.status === 'PASS').length;
  const progress = element('progress');
  progress.max = acceptance.length;
  progress.value = passed;
  progress.setAttribute('aria-label', 'Tiến độ nghiệm thu');
  return [card('Nghiệm thu ' + passed + '/12', progress,
    element('p', 'Mỗi nút tạo schema PostgreSQL mới riêng. PASS chỉ xác nhận schema đó, không xác nhận phiên demo đang mở.')),
    table('Kiểm tra trên PostgreSQL cô lập',
    ['Chức năng','Thao tác','Trạng thái','Mong đợi','Phạm vi chạy','Thực tế / lỗi'], acceptance.map((test, index) => {
      const button = element('button', 'Chạy kiểm tra ' + (index + 1));
      button.disabled = busy;
      button.dataset.verify = index + 1;
      button.addEventListener('click', () => void verifyCase(index));
      const result = test.actual ? element('code', JSON.stringify(test.actual)) : test.error;
      return [test.name,button,tag(test.status, test.status === 'PASS' ? 'success' : 'warning'),test.expected,
        test.scope ?? 'Chưa chạy',result];
    }))];
}

async function verifyCase(index) {
  const test = acceptance[index];
  Object.assign(test, { status: 'Đang chạy', error: null, actual: null, scope: null });
  await request('/verify/' + (index + 1), 'POST', false, {}, test);
}

async function trigger(action) {
  const selectedHousehold = household;
  const form = $('demo-input');
  const input = form ? Object.fromEntries(new FormData(form)) : {};
  let body = {};
  if (action === 'sale') body = { amount: Number(input.amount), sector: input.sector,
    cash: Number(input.cash), transfer: Number(input.transfer), profile: input.profile };
  if (['duplicate','cancel','match','unmatch','confirm'].includes(action)) body = { id: input.selection || undefined };
  if (action === 'refund') body = { id: input.selection || undefined, amount_vnd: Number(input.refund_vnd) };
  if (action === 'unmatch') body.unmatch = true;
  if (action === 'expense') body = { input: { ...input, amount_vnd: Number(input.amount_vnd) } };
  if (action === 'upload') {
    if (!input.csv?.size || input.csv.size > 1048576) return feedback('Chọn file CSV có kích thước từ 1 byte đến 1 MiB.', 'error');
    body = { csv: await input.csv.text() };
    if (busy || selectedHousehold !== household) return;
  }
  if (action === 'reset' || action === 'run') {
    ledgerQuery = {};
    filteredLedger = null;
  }
  if (action === 'reset') for (const test of acceptance) Object.assign(test, { status: 'Chưa kiểm tra', error: null, actual: null });
  await request('/action/' + ({ unmatch: 'match', upload: 'import' }[action] || action), 'POST', false, body);
}

function render() {
  const { title, subtitle, actions } = views[active];
  const selectedHousehold = state?.households?.find(item => item.id === household);
  $('title').textContent = title;
  $('description').textContent = selectedHousehold
    ? subtitle.replace(/Hộ A|hộ A/g, selectedHousehold.name)
    : subtitle;
  for (const link of $('navigation').children) {
    if (link.hash === `#${active}`) link.setAttribute('aria-current', 'page');
    else link.removeAttribute('aria-current');
  }
  $('actions').replaceChildren(...actions.map((action, index) => {
    const button = element('button', labels[action], index === 0 ? 'primary' : '');
    button.type = 'button';
    button.dataset.action = action;
    button.disabled = busy || !state || (!['demo-a','demo-b'].includes(household)) ||
      (household === 'demo-b' && !['isolation','run','reset','security','migration','locked','concurrent','rollback'].includes(action));
    button.addEventListener('click', () => void trigger(action));
    return button;
  }));
  const totals = state?.totals;
  const ledger = items(state?.ledger);
  const events = items(state?.events);
  const summary = rangeState ?? state;
  const panels = {
    overview: () => overview(totals, ledger),
    sales: () => {
      const form = inputForm('Nhập giao dịch sandbox',
        control('profile','Cửa hàng mô phỏng','select','grocery', [['grocery','Tạp hóa Hoa Mai'],['rice','Quán cơm Bếp Nhà'],['repair','Tiệm sửa xe Minh Phát']]),
        control('sector','Nhóm ngành','select','GOODS_DISTRIBUTION', demoIndustries.map(([code,name,supported]) => [code, `${name}${supported ? '' : ' · API chưa hỗ trợ'}`, !supported])),
        control('amount','Tổng giao dịch VNĐ','number',150000), control('cash','Tiền mặt VNĐ','number',0),
        control('transfer','Chuyển khoản VNĐ','number',150000),
        control('selection','Giao dịch đã tạo','select',state?.sales?.at(-1)?.id ?? '',
          [['','Chọn giao dịch'], ...(state?.sales ?? []).map(row => [row.id, money(row.amount_vnd) + (row.cancelled ? ' · Đã hủy' : '') + ' · ' + row.id.slice(0,8)])]),
        control('refund_vnd','Số tiền hoàn VNĐ','number',75000));
      const profile = form.querySelector('[name="profile"]');
      const sector = form.querySelector('[name="sector"]');
      profile.addEventListener('change', () => { sector.value = profile.value === 'grocery' ? 'GOODS_DISTRIBUTION' : 'SERVICE'; });
      const amount = form.querySelector('[name="amount"]');
      const cash = form.querySelector('[name="cash"]');
      const transfer = form.querySelector('[name="transfer"]');
      const rebalance = () => { transfer.value = String(Math.max(0, Number(amount.value) - Number(cash.value))); };
      amount.addEventListener('input', rebalance);
      cash.addEventListener('input', rebalance);
      const salesRows = items(state?.sales).map(sale => [demoShopNames[sale.profile] ?? sale.profile, sale.sector_code,
        money(sale.amount_vnd), money(sale.payments.filter(payment => payment.method === 'CASH').reduce((sum, payment) => sum + payment.amount_vnd, 0)),
        money(sale.payments.filter(payment => payment.method !== 'CASH').reduce((sum, payment) => sum + payment.amount_vnd, 0)),
        sale.cancelled ? tag('Đã hủy · có reversal', 'warning') : sale.refunded_vnd ? tag('Đã hoàn ' + money(sale.refunded_vnd), 'warning') : tag('Đã ghi sổ', 'success')]);
      return [form, card('Dữ liệu cửa hàng demo', element('p', 'Tạp hóa Hoa Mai: phân phối hàng hóa · Quán cơm Bếp Nhà: dịch vụ · Tiệm sửa xe Minh Phát: dịch vụ. Có thể ghi nhiều giao dịch ở các nhóm ngành được hỗ trợ và chia một giao dịch giữa tiền mặt/chuyển khoản. Dữ liệu chỉ ở PostgreSQL sandbox. Nếu kỳ demo đã chốt, chọn Khôi phục dữ liệu demo để mở schema sạch; thao tác này xóa toàn bộ dữ liệu của phiên hiện tại.')),
        table('Giao dịch theo cửa hàng', ['Cửa hàng', 'Ngành', 'Tổng', 'Tiền mặt', 'Chuyển khoản', 'Trạng thái'], salesRows),
        ledgerTable('Bút toán bán hàng, thanh toán và reversal', ledger.filter(row => /SALE|REVERSAL/.test(row.ref_type) || /SALE|REVERSAL/.test(row.type)))];
    },
    ledger: () => [card('Hộ kinh doanh', householdChooser()), ledgerFilters(), ledgerTable('Bảng bút toán', filteredLedger ?? ledger)],
    expense: () => [inputForm('Thông tin chi phí', control('amount_vnd','Số tiền VNĐ','number',20000),
      control('date','Ngày chi','date','2026-10-30'), control('category','Danh mục','text','supplies'),
      control('vendor','Nhà cung cấp','text','')), expenseCard('Chi phí thủ công', state?.expense), ledgerTable('Bút toán chi phí', ledger.filter(row => row.type === 'EXPENSE'))],
    ocr: () => [inputForm('Chọn khoản chi OCR', control('selection','Khoản chi','select',state?.ocr?.id ?? '',
      [['','Chọn khoản chi'], ...items(state?.ocrEntries).map(row => [row.id, money(row.amount_vnd) + ' · ' + row.id.slice(0,8)])])),
      table('Chi phí OCR', ['Ngày','Số tiền','Trạng thái','Mã'], items(state?.ocrEntries).map(row =>
        [row.date, money(row.amount_vnd), row.confirmed ? 'Đã xác nhận' : 'Chờ xác nhận', row.id])),
      expenseCard('Khoản chi OCR', state?.ocr), ledgerTable('Bút toán chi phí', ledger.filter(row => row.type === 'EXPENSE'))],
    bank: () => [inputForm('Sao kê CSV', control('csv','Chọn file CSV','file',''),
      control('selection','Dòng sao kê','select',items(state?.bank)[0]?.id ?? '',
        [['','Chọn dòng sao kê'], ...items(state?.bank).map(row => [row.id, row.txn_date + ' · ' + row.description + ' · ' + money(row.amount_vnd)])])),
      bankTable(items(state?.bank)), eventTable('Kết quả nhập và đối soát', events.filter(event => ['import', 'match', 'locked'].includes(event.action)))],
    summary: () => [filters(), metrics(summary?.totals), chart(summary?.totals),
      ...(summaryMode !== 'month' ? [summaryTable('Theo ngày', summary?.day)] : []),
      ...(summaryMode !== 'day' ? [summaryTable('Theo tháng', summary?.month)] : [])],
    reports: () => [card('Phạm vi demo', element('p', 'Ba endpoint sandbox đọc Ledger và fixture Sales/Catalog trong PostgreSQL rehearsal schema. Đây không phải báo cáo kế toán chính thức.')),
      table('Lợi nhuận ngày', ['Ngày', 'Doanh thu', 'Chi phí', 'Lợi nhuận'], state?.reports ? [[state.reports.dailyProfit.date, money(state.reports.dailyProfit.revenue_vnd), money(state.reports.dailyProfit.expense_vnd), money(state.reports.dailyProfit.profit_vnd)]] : []),
      table('Sản phẩm bán chạy', ['Sản phẩm', 'Số lượng', 'Doanh thu'], items(state?.reports?.topProducts).map(row => [row.name, value(row.qty), money(row.revenue_vnd)])),
      table('Dòng tiền', ['Ngày', 'Tiền vào', 'Tiền ra'], items(state?.reports?.cashflow).map(row => [row.date, money(row.inflow_vnd), money(row.outflow_vnd)]))],
    tax: () => [card('Hộ kinh doanh', householdChooser()), snapshotCard(state?.snapshot), taxDemoCard(state?.tax_demo), taxCoverageCard(state?.tax_config)],
    security: () => [card('Hộ kinh doanh', householdChooser()), ...acceptancePanel(), eventTable('Kiểm tra đã chạy', events.filter(event => ['security', 'isolation', 'concurrent', 'rollback', 'locked', 'migration'].includes(event.action)))],
    auto: () => [eventTable('Nhật ký chạy demo', events)],
  };
  const inspector = $('inspector');
  if (active !== 'overview' && inspector.parentElement !== $('trace-slot')) $('trace-slot').append(inspector);
  $('content').replaceChildren(...panels[active]());
}

function feedback(text, kind = 'success') {
  const node = $('feedback');
  node.hidden = false;
  node.textContent = text;
  node.dataset.kind = kind;
}

function connection(online) {
  const node = $('connection');
  node.dataset.status = online ? 'online' : 'offline';
  node.textContent = online ? 'PostgreSQL test · Đã kết nối' : 'Không kết nối được';
}

async function request(path, method = 'GET', filterRequest = false, body = {}, test) {
  const selectedHousehold = household;
  if (!test) {
    const [route, query] = path.split('?');
    const params = new URLSearchParams(query);
    params.set('household', selectedHousehold);
    path = route + '?' + params;
  }
  const focusedAction = document.activeElement?.dataset.action;
  busy = true;
  render();
  $('request').textContent = `${method} ${path}${method === 'POST' ? '\nContent-Type: application/json\n\n' + JSON.stringify(body.csv ? { csv: body.csv.slice(0, 1000) } : body, null, 2) : ''}`;
  $('response-status').textContent = 'Đang xử lý';
  $('response').textContent = 'Đang chờ phản hồi…';
  $('feedback').hidden = true;
  if (method === 'POST') feedback('Đang xử lý thao tác…');
  try {
    const options = method === 'POST' ? { method, headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : { method };
    const response = await fetch(path, options);
    $('response-status').textContent = `HTTP ${response.status}`;
    const payload = await response.json();
    const responseState = payload.state ?? payload;
    if (selectedHousehold !== household) return;
    if (response.ok && !test && responseState.household !== selectedHousehold) {
      throw new Error('Phản hồi không đúng hộ đang chọn.');
    }
    $('response').textContent = JSON.stringify(payload ?? null, null, 2);
    if (!response.ok) {
      const reason = payload.message ?? payload.error;
      throw new Error(typeof reason === 'string' ? reason : `Yêu cầu thất bại (HTTP ${response.status})`);
    }
    if (test) Object.assign(test, { status: 'PASS', actual: payload.actual, scope: payload.scope });
    else if (filterRequest === 'ledger') filteredLedger = payload.ledger;
    else if (filterRequest) rangeState = payload.state ?? payload;
    else {
      state = payload.state ?? payload;
      if (method === 'POST' && Object.values(ledgerQuery).some(Boolean)) {
        const params = new URLSearchParams({ ...ledgerQuery, household });
        const updated = await fetch('/state?' + params);
        if (updated.ok) filteredLedger = (await updated.json()).ledger;
        else filteredLedger = null;
      }
      rangeState = null;
      range = { ...dateRange };
    }
    connection(true);
    if (method === 'POST') {
      const action = path.split('?')[0].split('/').at(-1);
      const duplicate = action === 'duplicate' && payload.result?.duplicate;
      const label = body.unmatch ? labels.unmatch : body.csv ? labels.upload : labels[action];
      feedback(test ? 'PASS · ' + test.name : 'Đã xử lý · ' + (duplicate ?
        'Chống ghi trùng thành công, tổng và số bút toán giữ nguyên' : label));
    }
  } catch (error) {
    if (test) Object.assign(test, { status: 'FAIL', error: error.message });
    if (!state) connection(false);
    if ($('response-status').textContent === 'Đang xử lý') $('response-status').textContent = 'Lỗi kết nối';
    feedback(error.message, 'error');
  } finally {
    busy = false;
    render();
    if (focusedAction) $('actions').querySelector(`[data-action="${focusedAction}"]`)?.focus({ preventScroll: true });
  }
}

$('mobile-menu').addEventListener('click', event => {
  const button = event.currentTarget;
  button.setAttribute('aria-expanded', String(button.getAttribute('aria-expanded') !== 'true'));
});

for (const [name, { title }] of Object.entries(views)) {
  const link = element('a');
  link.href = `#${name}`;
  link.append(icon(name), document.createTextNode(title));
  $('navigation').append(link);
}
window.addEventListener('hashchange', setView);
setView();
void request('/state', 'GET');
