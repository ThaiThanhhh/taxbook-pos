const http = require('node:http');
const { readFile } = require('node:fs/promises');
const { join } = require('node:path');
const { openSession } = require('./session.cjs');
const { verify } = require('./acceptance.cjs');

const port = Number(process.env.DEMO_PORT || '4317');
const origin = 'http://127.0.0.1:' + port;
const assets = {
  '/': ['index.html', 'text/html; charset=utf-8'],
  '/app.js': ['app.js', 'text/javascript; charset=utf-8'],
  '/style.css': ['style.css', 'text/css; charset=utf-8'],
};

function json(response, status, body) {
  response.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
  response.end(JSON.stringify(body));
}

async function payload(request) {
  const chunks = [];
  let length = 0;
  for await (const chunk of request) {
    length += chunk.length;
    if (length <= 6291456) chunks.push(chunk);
  }
  if (length > 6291456) throw Object.assign(new Error('Payload too large.'), { status: 413 });
  try {
    const value = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (value && typeof value === 'object' && !Array.isArray(value)) return value;
  } catch {}
  throw Object.assign(new Error('Expected a JSON object.'), { status: 400 });
}

async function main() {
  if (process.env.NODE_ENV === 'production') throw new Error('Web Demo chỉ dùng cho môi trường local/test.');
  if (!Number.isInteger(port) || port < 1024 || port > 65535) throw new Error('DEMO_PORT không hợp lệ.');
  const url = new URL(process.env.TEST_DATABASE_URL || 'about:blank');
  if (!['postgres:', 'postgresql:'].includes(url.protocol) ||
      !['127.0.0.1', 'localhost'].includes(url.hostname) ||
      url.pathname !== '/taxbook_sales_test') throw new Error('Cần PostgreSQL loopback dành riêng cho taxbook_sales_test');
  let session = await openSession();
  let queue = Promise.resolve();
  async function handle(request, response) {
    response.setHeader('Cache-Control', 'no-store');
    response.setHeader('X-Content-Type-Options', 'nosniff');
    response.setHeader('Content-Security-Policy', "default-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'none'");
    if (request.headers.host !== '127.0.0.1:' + port) return json(response, 403, { error: 'Host không hợp lệ.' });
    const target = new URL(request.url, origin);
    if (request.method === 'POST' && target.pathname === '/control/stop' && process.env.DEMO_CONTROL &&
        request.headers['x-demo-control'] === process.env.DEMO_CONTROL) {
      server.close();
      await session.close();
      return json(response, 200, { stopped: true });
    }
    if (request.method === 'GET' && Object.hasOwn(assets, target.pathname)) {
      const [file, type] = assets[target.pathname];
      response.writeHead(200, { 'Content-Type': type });
      response.end(await readFile(join(__dirname, 'public', file)));
    } else if (request.method === 'POST' && target.pathname === '/households') {
      if (request.headers.origin !== origin || request.headers['content-type'] !== 'application/json') {
        return json(response, 403, { error: 'Yêu cầu phải đến từ trang demo cùng origin.' });
      }
      const body = await payload(request);
      const household = await session.createHousehold(body.name);
      json(response, 201, { household, households: await session.households() });
    } else if (request.method === 'GET' && target.pathname === '/state') {
      const from = target.searchParams.get('from'), to = target.searchParams.get('to');
      json(response, 200, await session.state(from === null && to === null ? undefined : { from, to }, {
        household: target.searchParams.get('household') ?? undefined, book: target.searchParams.get('book'),
        ledgerFrom: target.searchParams.get('ledgerFrom'), ledgerTo: target.searchParams.get('ledgerTo'),
      }));
    } else if (request.method === 'GET' && target.pathname === '/tax/return-draft') {
      const household = target.searchParams.get('household') ?? 'demo-a';
      if (!(await session.hasHousehold(household))) return json(response, 404, { error: 'Hộ demo không tồn tại.' });
      const draft = await session.returnDraft(target.searchParams.get('format') ?? 'pdf', household);
      response.writeHead(200, { 'Content-Type': draft.type, 'Content-Disposition': draft.disposition,
        'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
      response.end(draft.data);
    } else if (request.method === 'POST' && /^\/action\/[a-z]+$/.test(target.pathname) || request.method === 'POST' && /^\/verify\/(?:[1-9]|1[0-2])$/.test(target.pathname)) {
      if (request.headers.origin !== origin || request.headers['content-type'] !== 'application/json') {
        return json(response, 403, { error: 'Yêu cầu phải đến từ trang demo cùng origin.' });
      }
      const body = await payload(request);
      if (target.pathname.startsWith('/verify/')) {
        const environment = { ...process.env };
        let test;
        try {
          test = await openSession();
          json(response, 200, {
            scope: 'Schema PostgreSQL sạch, độc lập với phiên demo đang mở',
            actual: await verify(test, Number(target.pathname.split('/').at(-1))),
          });
        } finally {
          try { if (test) await test.close(); }
          finally {
            for (const name of ['DATABASE_URL','JWT_SECRET','JWT_ISSUER','JWT_AUDIENCE','TAX_CONFIG_DIR','TAX_DEMO_ENABLED']) {
              if (environment[name] === undefined) delete process.env[name];
              else process.env[name] = environment[name];
            }
          }
        }
        return;
      }
      const action = target.pathname.split('/').at(-1);
      const household = target.searchParams.get('household') ?? 'demo-a';
      if (!(await session.hasHousehold(household))) return json(response, 404, { error: 'Hộ demo không tồn tại.' });
      if (!['demo-a', 'demo-b'].includes(household)) return json(response, 403, { error: 'Hộ mới trong phiên demo chỉ hỗ trợ xem sổ; các thao tác mẫu chỉ chạy trên Hộ A/B.' });
      if (household === 'demo-b' && !['security','isolation','migration','locked','concurrent','rollback','run','reset'].includes(action)) {
        return json(response, 403, { error: 'Thao tác này chỉ áp dụng cho hộ A.' });
      }
      if (action === 'reset' || action === 'run') {
        const next = await openSession();
        const previous = session;
        session = next;
        await previous.close();
      }
      const result = action === 'reset' ? { reset: true } : action === 'run' ? await session.run() : await session.act(action, { ...body, viewHousehold: household });
      json(response, 200, { result, state: await session.state(undefined, { household }) });
    } else if (request.method === 'GET' && target.pathname === '/favicon.ico') {
      response.writeHead(204).end();
    } else {
      json(response, 404, { error: 'Không tìm thấy.' });
    }
  }
  const server = http.createServer((request, response) => {
    queue = queue.then(() => handle(request, response)).catch(error => {
      const periodLocked = error.code === '23514' && error.message === 'Demo-confirmed period is locked';
      const status = periodLocked ? 409 : error.getStatus?.() || error.status || 500;
      if (status === 500) console.error('Demo action failed:', error.code || error.name);
      if (!response.headersSent) json(response, status, {
        ...(periodLocked ? { code: 'PERIOD_LOCKED' } : {}),
        error: periodLocked ? 'Kỳ thuế demo đã chốt; khôi phục phiên demo trước khi tạo giao dịch mới.'
          : status === 500 && !request.url.startsWith('/verify/') ? 'Lỗi nội bộ khi xử lý demo.' : error.message,
        details: error.details,
      });
      else response.end();
    });
  });
  try {
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(port, '127.0.0.1', resolve);
    });
  } catch (error) {
    await session.close();
    throw error;
  }
  console.log('READY ' + origin);
  function stop() {
    server.close(async () => {
      try { await queue; await session.close(); }
      catch { process.exitCode = 1; }
    });
  }
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
}

main().catch(error => {
  console.error('Không thể khởi động Web Demo:', error.code || error.message);
  process.exitCode = 1;
});
