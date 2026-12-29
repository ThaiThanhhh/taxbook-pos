import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import type { INestApplication } from '@nestjs/common';
import { sign } from 'jsonwebtoken';
import { createApp } from '../../app';
import { Database } from '../../common/database';

const describeWithDatabase = process.env.DATABASE_URL ? describe : describe.skip;

describeWithDatabase('GET /sync/changes on PostgreSQL', () => {
  const householdA = `sync-a-${randomUUID()}`;
  const householdB = `sync-b-${randomUUID()}`;
  const draftId = randomUUID();
  const version = `sync-fixture-${draftId}`;
  const previous = { JWT_SECRET: process.env.JWT_SECRET, TAX_DEMO_ENABLED: process.env.TAX_DEMO_ENABLED,
    TAX_DEMO_READ_VERSION: process.env.TAX_DEMO_READ_VERSION };
  let database: Database;
  let app: INestApplication;
  let base: string;
  let ready = false;

  const token = (household: string, role = 'OWNER') => sign({ household_id: household, role }, process.env.JWT_SECRET!, {
    algorithm: 'HS256', issuer: process.env.JWT_ISSUER ?? 'taxbook-pos',
    audience: process.env.JWT_AUDIENCE ?? 'taxbook-pos-api', expiresIn: '5m',
  });
  const pull = (query = '', bearer?: string) => fetch(`${base}/sync/changes${query}`, {
    headers: bearer ? { authorization: `Bearer ${bearer}` } : {},
  });
  const since = (value: string) => `?since=${encodeURIComponent(value)}`;
  const fields = { unit: 'piece', price_vnd: 123_000, sector_code: 'OTHER' };
  const write = async (household: string, body: object, productId?: string) => {
    const response = await fetch(`${base}/products${productId ? `/${productId}` : ''}`, {
      method: productId ? 'PUT' : 'POST',
      headers: { authorization: `Bearer ${token(household)}`, 'content-type': 'application/json' },
      body: JSON.stringify(body),
    });
    expect(response.status).toBe(productId ? 200 : 201);
    return response.json();
  };

  beforeAll(async () => {
    const url = new URL(process.env.DATABASE_URL!);
    expect(['localhost', '127.0.0.1']).toContain(url.hostname);
    expect(url.pathname).toBe('/taxbook_sales_test');
    Object.assign(process.env, { JWT_SECRET: randomUUID(), TAX_DEMO_ENABLED: 'true', TAX_DEMO_READ_VERSION: version });
    database = new Database();
    expect((await database.query('SELECT current_database() AS db')).rows[0]?.db).toBe('taxbook_sales_test');
    ready = true;
    const draft = JSON.parse(await readFile('../config/tax/fixtures/tax-params.2026.2-draft.fixture.json', 'utf8'));
    await database.query(`INSERT INTO tax_param_set (id,version,effective_from,status,payload)
      VALUES ($1,$2,$3,'DRAFT_UNVERIFIED',$4::jsonb)`, [draftId, version, draft.effective_from, JSON.stringify({ ...draft, version })]);
    app = await createApp(database);
    await app.listen(0, '127.0.0.1');
    base = `${await app.getUrl()}/api/v1`;
  });

  afterAll(async () => {
    try {
      if (ready) {
        await database.query('DELETE FROM public.products WHERE household_id IN ($1,$2)', [householdA, householdB]);
        await database.query('DELETE FROM tax_param_set WHERE id=$1', [draftId]);
      }
    } finally {
      if (app) await app.close(); else if (database) await database.onModuleDestroy();
      for (const [key, value] of Object.entries(previous)) {
        if (value === undefined) delete process.env[key]; else process.env[key] = value;
      }
    }
  });

  test('rejects unauthenticated, forbidden and malformed requests', async () => {
    const valid = since('2026-01-01T00:00:00Z');
    expect((await pull(valid)).status).toBe(401);
    expect((await pull(valid, 'fake-access-sync')).status).toBe(401);
    expect((await pull(valid, token(householdA, 'STAFF'))).status).toBe(403);
    for (const query of ['', since('2026-02-29T00:00:00Z'), since('2026-01-01T00:00:00'),
      valid + '&since=2026-02-01T00:00:00Z', valid + '&household_id=' + householdB]) {
      expect((await pull(query, token(householdA))).status).toBe(422);
    }
  });

  test('returns only caller changes, including deactivation, with a reusable precise watermark', async () => {
    const productA = await write(householdA, { ...fields, name: 'A only' });
    const productB = await write(householdB, { ...fields, name: 'B only' });
    const start = since('2026-01-01T07:00:00+07:00');
    const [responseA, responseB] = await Promise.all([pull(start, token(householdA)), pull(start, token(householdB))]);
    expect(responseA.status).toBe(200);
    expect(responseB.status).toBe(200);
    const latestA = await responseA.json();
    expect(latestA.products).toEqual([productA]);
    expect((await responseB.json()).products).toEqual([productB]);
    expect(latestA.server_time).toMatch(/\.\d{6}Z$/);
    expect(latestA.tax_param_set).toMatchObject({ id: draftId, version, status: 'DRAFT_UNVERIFIED', approved_by: null, official: false });

    const boundary = await pull(since(productA.updated_at), token(householdA));
    expect((await boundary.json()).products).toEqual([]);
    const updated = await write(householdA, { ...fields, version: 1, name: 'A only', is_active: false }, productA.id);
    const delta = await pull(since(latestA.server_time), token(householdA));
    expect(delta.status).toBe(200);
    const payload = await delta.json();
    expect(payload.products).toEqual([expect.objectContaining({ ...updated, is_active: false, version: 2 })]);
    expect((await (await pull(since(payload.server_time), token(householdA))).json()).products).toEqual([]);
  });

  test('overlapping writes and pulls expose each latest product version without skipping the watermark', async () => {
    const initial = await pull(since('2026-01-01T00:00:00Z'), token(householdA));
    const { server_time } = await initial.json();
    const sameHouseWrites = Array.from({ length: 8 }, (_, index) => write(householdA, { ...fields, name: `Race ${index}` }));
    const [during, foreign, written] = await Promise.all([
      pull(since(server_time), token(householdA)),
      write(householdB, { ...fields, name: 'Foreign concurrent write' }),
      Promise.all(sameHouseWrites),
    ]);
    expect(during.status).toBe(200);
    const first = await during.json();
    const after = await pull(since(first.server_time), token(householdA));
    expect(after.status).toBe(200);
    const second = await after.json();
    const observed = [...first.products, ...second.products].map(product => product.id);
    expect(observed.sort()).toEqual(written.map(product => product.id).sort());
    expect(observed).not.toContain(foreign.id);
    const updated = await write(householdA, { ...fields, name: written[0].name, version: 1, is_active: false }, written[0].id);
    const last = await pull(since(second.server_time), token(householdA));
    expect(last.status).toBe(200);
    expect((await last.json()).products).toEqual([updated]);
  });
});
