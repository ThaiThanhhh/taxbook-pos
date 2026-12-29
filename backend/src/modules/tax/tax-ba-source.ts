import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

export const CURRENT_BA_DRAFT_VERSION = '2026.3-draft';
export const HISTORICAL_BA_DRAFT_VERSION = '2026.2-draft';

export function loadBaDraftSource<T>(parameterVersion = CURRENT_BA_DRAFT_VERSION) {
  const historical = parameterVersion === HISTORICAL_BA_DRAFT_VERSION ||
    parameterVersion.startsWith(HISTORICAL_BA_DRAFT_VERSION + '-') || parameterVersion === 'WEB_DEMO_2026.2_DRAFT';
  const version = historical ? HISTORICAL_BA_DRAFT_VERSION : CURRENT_BA_DRAFT_VERSION;
  const file = historical ? 'tax/tax-params.v1.json' : 'tax/tax-params.2026.3-draft.json';
  const config = JSON.parse(readFileSync(resolve('..', file), 'utf8')) as T & {
    schema_version: number; version: string; status: string; updated_at: string;
  };
  if (config.schema_version !== 2 || config.version !== version || config.status !== 'DRAFT_UNVERIFIED') {
    throw new Error(`Expected unverified BA schema v2 / ${version} in ${file}`);
  }
  return { config, source: `${file} v2, version ${version} (Ngọc Thái, ${config.updated_at}); DRAFT_UNVERIFIED, sandbox only.` };
}
