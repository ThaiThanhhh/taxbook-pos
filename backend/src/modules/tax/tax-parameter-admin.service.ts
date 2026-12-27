import { ConflictException, ForbiddenException, Injectable, NotFoundException, ServiceUnavailableException, UnprocessableEntityException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { resolve } from 'node:path';
import { Database } from '../../common/database';
import type { Principal } from '../../common/http';
import { assertTaxDemoEnvironment, taxDemoReadVersion } from './tax-demo';
import { parseTaxParameter, selectApprovedTaxParameter } from './tax-parameter-config';
import type { TaxParameterConfig } from './tax-parameter-config';
import { date, idempotent, uuid } from '../ledger/helpers';
import { loadParams, selectParams } from './tax-params';

@Injectable()
export class TaxParameterAdminService {
  constructor(private readonly database: Database) {}

  async createDraft(principal: Principal, raw: Record<string, unknown>, key: string) {
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    assertTaxDemoEnvironment(); uuid(key, 'Idempotency-Key');
    const input = Object.fromEntries(Object.entries(raw).filter(([name, value]) =>
      value !== undefined && name !== 'id' && name !== 'approved_by'));
    const normalized = { ...input, status: 'DRAFT_UNVERIFIED' };
    let parsed: TaxParameterConfig;
    try { parsed = parseTaxParameter(normalized); }
    catch (error) { throw new UnprocessableEntityException({ code: 'VALIDATION_FAILED', message: 'Invalid tax parameter', details: [{ field: 'parameter', reason: (error as Error).message }] }); }
    return this.database.transaction(async client => {
      await client.query('SELECT pg_advisory_xact_lock(hashtext($1),hashtext($2))', ['tax-param-version', parsed.version]);
      await client.query('SELECT pg_advisory_xact_lock(hashtext($1),hashtext($2))', ['tax-param-key', key]);
      return idempotent(client, 'global-tax-admin', 'tax-parameter-create', key, parsed.raw, async () => {
        const id = randomUUID();
        try {
          await client.query(`INSERT INTO tax_param_set(id,version,effective_from,effective_to,status,approved_by,payload)
            VALUES ($1,$2,$3,$4,'DRAFT_UNVERIFIED',NULL,$5::jsonb)`,
          [id, parsed.version, parsed.effective_from, parsed.effective_to, JSON.stringify({ ...parsed.raw, id })]);
        } catch (error) {
          if ((error as { code?: string }).code === '23505') throw new ConflictException('Tax parameter version already exists');
          throw error;
        }
        await client.query(`INSERT INTO tax_param_audit(id,param_set_id,actor_role,action,details)
          VALUES ($1,$2,'ADMIN','PARAMETER_DRAFT_CREATED',$3::jsonb)`, [randomUUID(), id, JSON.stringify({ version: parsed.version })]);
        return { ...parsed.raw, id, status: 'DRAFT_UNVERIFIED', approved_by: null, official: false };
      });
    });
  }

  async list(principal: Principal) {
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    assertTaxDemoEnvironment();
    const result = await this.database.query(`SELECT id,version,effective_from::text,effective_to::text,status,approved_by,payload
      FROM tax_param_set ORDER BY effective_from DESC,version`);
    return { items: result.rows.map(row => ({ ...row, official: row.status === 'APPROVED' })) };
  }

  async get(principal: Principal, id: string) {
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    assertTaxDemoEnvironment(); uuid(id, 'parameter_id');
    const result = await this.database.query(`SELECT id,version,effective_from::text,effective_to::text,status,approved_by,payload
      FROM tax_param_set WHERE id=$1`, [id]);
    if (!result.rows.length) throw new NotFoundException('Tax parameter set not found');
    return { ...result.rows[0], official: result.rows[0].status === 'APPROVED' };
  }

  async audit(principal: Principal, id: string) {
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    assertTaxDemoEnvironment(); uuid(id, 'parameter_id');
    const found = await this.database.query('SELECT id FROM tax_param_set WHERE id=$1', [id]);
    if (!found.rows.length) throw new NotFoundException('Tax parameter set not found');
    const result = await this.database.query(`SELECT id,action,actor_role,details,created_at::text
      FROM tax_param_audit WHERE param_set_id=$1 ORDER BY created_at,id`, [id]);
    return { items: result.rows };
  }

  async effective(asOf: string): Promise<TaxParameterConfig | undefined> {
    date(asOf, 'as_of');
    const result = await this.database.query<{ id: string; approved_by: string; payload: unknown }>(`SELECT id,approved_by,payload
      FROM tax_param_set WHERE status='APPROVED' AND effective_from<=$1::date
        AND (effective_to IS NULL OR effective_to >= $1::date) ORDER BY version`, [asOf]);
    const parameters = result.rows.map(row => {
      const payload = typeof row.payload === 'string' ? JSON.parse(row.payload) as Record<string, unknown> : row.payload as Record<string, unknown>;
      return parseTaxParameter({ ...payload, id: row.id, approved_by: row.approved_by, status: 'APPROVED' });
    });
    return selectApprovedTaxParameter(parameters, asOf);
  }

  async readableParams(asOf: string) {
    let stored;
    try { stored = await this.effective(asOf); }
    catch (error) { console.error(error); throw new ServiceUnavailableException('Approved tax configuration is invalid'); }
    if (stored) return stored.raw;
    let params;
    try { params = await loadParams(resolve(process.env.TAX_CONFIG_DIR ?? '../config/tax')); }
    catch (error) { console.error(error); throw new ServiceUnavailableException('Tax configuration unavailable'); }
    return selectParams(params, asOf) ?? await this.effectiveDemo(asOf);
  }

  async getDraftForCalculation(principal: Principal, id: string): Promise<TaxParameterConfig> {
    if (principal.role !== 'ADMIN') throw new ForbiddenException();
    assertTaxDemoEnvironment(); uuid(id, 'parameter_id');
    const result = await this.database.query<{ id: string; status: string; approved_by: string | null; payload: unknown }>(
      'SELECT id,status,approved_by,payload FROM tax_param_set WHERE id=$1', [id]);
    if (!result.rows.length) throw new NotFoundException('Tax parameter set not found');
    if (result.rows[0].status !== 'DRAFT_UNVERIFIED') throw new ForbiddenException('Only unverified drafts can be calculated in sandbox');
    const payload = typeof result.rows[0].payload === 'string' ? JSON.parse(result.rows[0].payload) as Record<string, unknown> : result.rows[0].payload as Record<string, unknown>;
    return parseTaxParameter({ ...payload, id, status: 'DRAFT_UNVERIFIED' });
  }

  async effectiveDemo(asOf: string) {
    const version = taxDemoReadVersion();
    if (!version) return undefined;
    const result = await this.database.query<{ id: string; payload: Record<string, unknown> }>(`SELECT id,payload
      FROM tax_param_set WHERE status='DRAFT_UNVERIFIED' AND approved_by IS NULL
        AND version=$2 AND effective_from<=$1::date AND (effective_to IS NULL OR effective_to >= $1::date)
        AND current_database()='taxbook_sales_test'`, [asOf, version]);
    const row = result.rows[0];
    if (!row) return undefined;
    const parameter = parseTaxParameter({ ...row.payload, id: row.id });
    if (parameter.legacy || parameter.status !== 'DRAFT_UNVERIFIED') return undefined;
    return {
      ...parameter.raw,
      annual_threshold_vnd: parameter.annual_exemption_threshold_vnd,
      sectors: Object.entries(parameter.industry_groups).map(([code, rate]) => ({
        code, vat_rate: rate.vat_rate, pit_rate: rate.pit_ratio,
      })),
      approved_by: null,
      official: false as const,
    };
  }
}
