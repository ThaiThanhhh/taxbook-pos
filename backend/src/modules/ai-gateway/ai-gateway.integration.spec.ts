import 'reflect-metadata';
import { randomBytes } from 'node:crypto';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import type { INestApplication } from '@nestjs/common';
import { sign } from 'jsonwebtoken';
import { createApp } from '../../app';
import { Database } from '../../common/database';

const testSigningKey = randomBytes(32).toString('hex');
const pngSignature = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
const trace = { error: { code: 'VALIDATION_FAILED', message: 'Upstream payload', details: [], trace_id: 'upstream-trace' } };
const received: Array<{ url: string; authorization?: string; contentType?: string; body: Buffer }> = [];
const upstream = createServer(async (request, response) => {
  const chunks: Buffer[] = [];
  for await (const chunk of request) chunks.push(chunk);
  const body = Buffer.concat(chunks);
  received.push({ url: request.url!, authorization: request.headers.authorization, contentType: request.headers['content-type'], body });
  if (request.url?.includes('stall') || body.includes('timeout')) return;
  response.setHeader('Content-Type', 'application/json');
  if (body.includes('upstream validation')) {
    response.writeHead(422).end(JSON.stringify(trace));
  } else if (body.includes('mock response')) {
    response.end(JSON.stringify({ is_mock: true }));
  } else {
    response.end(JSON.stringify({ ok: true }));
  }
});

const oldEnv = { ...process.env };
let app: INestApplication;
let upstreamUrl: string;
let base: string;

function authorization(household_id: string) {
  return 'Bearer ' + sign({ household_id, role: 'OWNER' }, testSigningKey, {
    algorithm: 'HS256', issuer: 'taxbook-pos', audience: 'taxbook-pos-api', expiresIn: '2m',
  });
}

function ask(token?: string, body: object = { question: 'Chi phí tháng này?', period: '2026-12' }) {
  return fetch(base + '/ask', { method: 'POST', body: JSON.stringify(body), headers: {
    'content-type': 'application/json', ...(token ? { authorization: token } : {}),
  } });
}

function imageForm(size: number, type = 'image/png', marker = '') {
  const bytes = Buffer.alloc(size);
  pngSignature.copy(bytes);
  bytes.write(marker, pngSignature.length);
  const form = new FormData();
  form.set('image', new Blob([new Uint8Array(bytes)], { type }), 'invoice.png');
  return form;
}

function ocr(body: FormData) {
  return fetch(base + '/expense-ocr', { method: 'POST', body, headers: { authorization: authorization('house-a') } });
}

beforeAll(async () => {
  await new Promise<void>(resolve => upstream.listen(0, '127.0.0.1', resolve));
  upstreamUrl = `http://127.0.0.1:${(upstream.address() as AddressInfo).port}`;
  Object.assign(process.env, {
    JWT_SECRET: testSigningKey,
    JWT_ISSUER: 'taxbook-pos', JWT_AUDIENCE: 'taxbook-pos-api', AI_SERVICE_URL: upstreamUrl,
  });
  app = await createApp(new Database());
  await app.listen(0, '127.0.0.1');
  base = (await app.getUrl()) + '/api/v1/ai';
});

afterAll(async () => {
  await app?.close();
  upstream.closeAllConnections();
  await new Promise<void>(resolve => upstream.close(() => resolve()));
  for (const key of ['JWT_SECRET', 'JWT_ISSUER', 'JWT_AUDIENCE', 'AI_SERVICE_URL']) {
    if (oldEnv[key] === undefined) delete process.env[key];
    else process.env[key] = oldEnv[key];
  }
});

test('authenticates first and forwards only the caller token, fixed route and intended request data', async () => {
  const before = received.length;
  const tokenA = authorization('house-a');
  const tokenB = authorization('house-b');
  expect((await ask()).status).toBe(401);
  expect((await ask('Bearer invalid')).status).toBe(401);
  expect((await ask(tokenA, { question: 'test', household_id: 'house-b' })).status).toBe(422);
  expect(received).toHaveLength(before);
  expect((await ask(tokenA)).status).toBe(200);
  expect(received.at(-1)).toMatchObject({ url: '/ai/ask', authorization: tokenA });
  expect(JSON.parse(received.at(-1)!.body.toString())).toEqual({ question: 'Chi phí tháng này?', period: '2026-12' });
  expect((await fetch(base + '/suggestions?tag=tax&tag=ledger', { headers: { authorization: tokenB } })).status).toBe(200);
  expect(received.at(-1)).toMatchObject({ url: '/ai/suggestions?tag=tax&tag=ledger', authorization: tokenB });
});

test('preserves upstream JSON errors and rejects mock answers and unavailable upstreams', async () => {
  const token = authorization('house-a');
  const response = await ask(token, { question: 'upstream validation' });
  expect(response.status).toBe(422);
  expect(await response.json()).toEqual(trace);
  const mock = await ask(token, { question: 'mock response' });
  expect(mock.status).toBe(503);
  process.env.AI_SERVICE_URL = 'http://127.0.0.1:0';
  try {
    const unavailable = await ask(token);
    expect(unavailable.status).toBe(503);
    expect(await unavailable.json()).toMatchObject({ error: { code: 'PROVIDER_UNAVAILABLE' } });
  } finally { process.env.AI_SERVICE_URL = upstreamUrl; }
});

test('validates and forwards one multipart image at the 5 MiB boundary', async () => {
  const before = received.length;
  const limit = 5 * 1024 * 1024;
  expect((await ocr(new FormData())).status).toBe(422);
  expect((await ocr(imageForm(32, 'image/jpeg'))).status).toBe(422);
  expect((await ocr(imageForm(limit + 1))).status).toBe(422);
  expect(received).toHaveLength(before);
  // The Mobile repository uses Dio's default application/octet-stream.
  expect((await ocr(imageForm(limit, 'application/octet-stream'))).status).toBe(200);
  const forwarded = received.at(-1)!;
  const form = await new Response(new Uint8Array(forwarded.body), {
    headers: { 'content-type': forwarded.contentType! },
  }).formData();
  const file = form.get('image') as File;
  expect(file.size).toBe(limit);
  expect(file.type).toBe('image/png');
  expect(forwarded.authorization).toMatch(/^Bearer /);
});

test('ends stalled ask and OCR requests with the provider error at their own deadlines', async () => {
  const start = Date.now();
  const calls = [
    ask(authorization('house-a'), { question: 'timeout' }),
    ocr(imageForm(32, 'image/png', 'timeout')),
  ];
  await Promise.all(calls.map(async (call, index) => {
    const response = await call;
    expect(Date.now() - start).toBeGreaterThanOrEqual(index === 0 ? 14_500 : 19_500);
    expect(response.status).toBe(503);
    expect(await response.json()).toMatchObject({ error: { code: 'PROVIDER_UNAVAILABLE' } });
  }));
}, 25_000);
