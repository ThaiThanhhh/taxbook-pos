import 'reflect-metadata';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { Database } from '../common/database';
import { BankService } from '../modules/ledger/bank.service';
import { LedgerService } from '../modules/ledger/ledger.service';
import { LedgerSummaryService } from '../modules/ledger/ledger-summary.service';
import { TaxPeriodService } from '../modules/tax/tax-period.service';
import { migrate, migrationPlan } from './migrations';
import { sandbox } from './sandbox';

type SeedLedger = {
  id: string; household: string; date: string; amount: number; type: 'BANK'; ref: string;
};
type GroundTruth = { description: string; expectedLedgerId: string | null; kind: string };

function csvBenchmarkRows(rowCount = 1_000, household = 'benchmark-csv'): { csv: string; ledger: SeedLedger[]; truth: GroundTruth[] } {
  const ledger: SeedLedger[] = [];
  const truth: GroundTruth[] = [];
  const day = (index: number) => `2026-10-${String((index % 28) + 1).padStart(2, '0')}`;
  const addLedger = (date: string, amount: number, ref: string) => {
    const item = { id: randomUUID(), household, date, amount, type: 'BANK' as const, ref };
    ledger.push(item);
    return item;
  };
  const lines: string[] = ['txn_date,amount_vnd,description'];

  const uniqueCount = Math.floor(rowCount * 0.6);
  const amountDateCollisionCount = Math.floor(rowCount * 0.1);
  const dateAmountCollisionCount = Math.floor(rowCount * 0.1);
  const ambiguousCount = Math.floor(rowCount * 0.1);
  const extraCount = rowCount - uniqueCount - amountDateCollisionCount - dateAmountCollisionCount - ambiguousCount;
  for (let i = 0; i < uniqueCount; i++) {
    const date = day(i);
    const entry = addLedger(date, 1_000_000 + i, `exact-${i}`);
    const description = `exact-${String(i).padStart(4, '0')}`;
    lines.push(`${date},${entry.amount},${description}`);
    truth.push({ description, expectedLedgerId: entry.id, kind: 'unique_exact' });
  }
  for (let i = 0; i < amountDateCollisionCount; i++) {
    addLedger('2026-09-30', 2_000_000 + i, `date-collision-${i}`);
    const description = `same-amount-wrong-date-${String(i).padStart(3, '0')}`;
    lines.push(`2026-10-01,${2_000_000 + i},${description}`);
    truth.push({ description, expectedLedgerId: null, kind: 'same_amount_wrong_date' });
  }
  for (let i = 0; i < dateAmountCollisionCount; i++) {
    const date = day(i);
    addLedger(date, 3_000_000 + i, `amount-collision-${i}`);
    const description = `same-date-wrong-amount-${String(i).padStart(3, '0')}`;
    lines.push(`${date},${3_100_000 + i},${description}`);
    truth.push({ description, expectedLedgerId: null, kind: 'same_date_wrong_amount' });
  }
  for (let i = 0; i < ambiguousCount; i++) {
    const date = day(i);
    const first = addLedger(date, 4_000_000 + i, `ambiguous-a-${i}`);
    addLedger(date, 4_000_000 + i, `ambiguous-b-${i}`);
    const description = `ambiguous-${String(i).padStart(3, '0')}`;
    lines.push(`${date},${4_000_000 + i},${description}`);
    truth.push({ description, expectedLedgerId: first.id, kind: 'ambiguous_exact_pair' });
  }
  for (let i = 0; i < extraCount; i++) {
    const description = `extra-bank-line-${String(i).padStart(3, '0')}`;
    lines.push(`${day(i)},${5_000_000 + i},${description}`);
    truth.push({ description, expectedLedgerId: null, kind: 'extra_bank_line' });
  }
  const missingLedgerCount = Math.floor(rowCount * 0.05);
  for (let i = 0; i < missingLedgerCount; i++) addLedger(day(i), 6_000_000 + i, `missing-bank-line-${i}`);

  assert.equal(truth.length, rowCount);
  return { csv: `${lines.join('\n')}\n`, ledger, truth };
}

async function insertLedger(database: Database, rows: SeedLedger[]) {
  for (let offset = 0; offset < rows.length; offset += 500) {
    const batch = rows.slice(offset, offset + 500);
    const values: unknown[] = [];
    const tuples = batch.map((row, index) => {
      const base = index * 8;
      values.push(row.id, row.household, row.date, row.amount, row.ref, row.type, row.type, row.ref);
      return `($${base + 1},$${base + 2},$${base + 3},$${base + 4},$${base + 5},$${base + 6},$${base + 7},$${base + 8})`;
    });
    await database.query(`INSERT INTO ledger_entry
      (id,household_id,entry_date,amount_vnd,ref_id,book,type,ref_type)
      VALUES ${tuples.join(',')}`, values);
  }
}

function percentile(values: number[], percentileValue: number) {
  const sorted = [...values].sort((a, b) => a - b);
  return Number(sorted[Math.ceil(sorted.length * percentileValue) - 1].toFixed(2));
}

async function measure(work: () => Promise<unknown>, repeats = 20) {
  await work();
  const elapsed: number[] = [];
  for (let i = 0; i < repeats; i++) {
    const start = performance.now();
    await work();
    elapsed.push(performance.now() - start);
  }
  return { repeats, p50_ms: percentile(elapsed, 0.5), p95_ms: percentile(elapsed, 0.95), p99_ms: percentile(elapsed, 0.99) };
}

async function explain(database: Database, sql: string, params: unknown[]) {
  const result = await database.query<{ 'QUERY PLAN': Array<Record<string, any>> }>(
    `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ${sql}`, params);
  return result.rows[0]['QUERY PLAN'][0];
}

function planTree(node: Record<string, any>): Record<string, unknown> {
  return {
    node_type: node['Node Type'],
    relation: node['Relation Name'] ?? null,
    index: node['Index Name'] ?? null,
    estimated_rows: node['Plan Rows'],
    actual_rows: node['Actual Rows'],
    actual_loops: node['Actual Loops'],
    actual_time_ms: node['Actual Total Time'],
    shared_hit_blocks: node['Shared Hit Blocks'] ?? 0,
    shared_read_blocks: node['Shared Read Blocks'] ?? 0,
    children: (node.Plans ?? []).map((child: Record<string, any>) => planTree(child)),
  };
}

async function run() {
  const processUsageStart = process.resourceUsage();
  const fixture = await sandbox();
  let database: Database | undefined;
  try {
    const migration = await migrate(fixture.pool, await migrationPlan());
    process.env.DATABASE_URL = fixture.connectionString;
    database = new Database();
    const bank = new BankService(database);
    const ledger = new LedgerService(database);
    const summaries = new LedgerSummaryService(database);
    const periods = new TaxPeriodService(database, summaries);

    const csvMetrics: Record<string, unknown>[] = [];
    for (const rowCount of [100, 500, 1_000, 5_000]) {
      const household = `benchmark-csv-${rowCount}`;
      const csvData = csvBenchmarkRows(rowCount, household);
      await database.query('INSERT INTO ledger_household_lock(household_id) VALUES ($1)', [household]);
      await insertLedger(database, csvData.ledger);
      await database.query('ANALYZE ledger_entry');
      const importStart = performance.now();
      const imported = await bank.import(household, csvData.csv);
      const importMs = performance.now() - importStart;
      assert.deepEqual(imported, { imported: rowCount, auto_matched: 0, unmatched: rowCount });
      const retryMetrics = await measure(() => bank.import(household, csvData.csv), 20);
      assert.deepEqual(await bank.import(household, csvData.csv), { imported: 0, auto_matched: 0, unmatched: 0 });
      const beforeInvalid: number = Number((await database.query<{ count: string }>('SELECT count(*)::text AS count FROM bank_statement_line WHERE household_id=$1', [household])).rows[0].count);
      await assert.rejects(bank.import(household, `${csvData.csv}not-a-date,123,invalid-row\n`));
      const afterInvalid: number = Number((await database.query<{ count: string }>('SELECT count(*)::text AS count FROM bank_statement_line WHERE household_id=$1', [household])).rows[0].count);
      assert.equal(afterInvalid, beforeInvalid);

      const observed: { description: string; suggestion: string | null }[] = [];
      let cursor: string | undefined;
      let csvPageCount = 0;
      do {
        const result = await bank.list(household, { limit: 200, cursor });
        csvPageCount++;
        const rows = result.items as unknown as { description: string; suggested_ledger_id: string | null }[];
        observed.push(...rows.map(item => ({ description: item.description, suggestion: item.suggested_ledger_id })));
        cursor = result.next_cursor ?? undefined;
      } while (cursor);
      assert.equal(observed.length, rowCount);
      const actualByDescription = new Map(observed.map(item => [item.description, item.suggestion]));
      let correct = 0;
      let falseSuggestions = 0;
      let suggestions = 0;
      let suggestionsOnNonAmbiguousRows = 0;
      let ambiguousRowsAbstained = 0;
      for (const expected of csvData.truth) {
        const suggestion = actualByDescription.get(expected.description) ?? null;
        if (suggestion) suggestions++;
        if (suggestion && suggestion === expected.expectedLedgerId) correct++;
        if (suggestion && suggestion !== expected.expectedLedgerId) falseSuggestions++;
        if (expected.kind === 'ambiguous_exact_pair' && suggestion === null) ambiguousRowsAbstained++;
        if (expected.kind !== 'ambiguous_exact_pair' && suggestion !== null) suggestionsOnNonAmbiguousRows++;
      }
      const uniquePositives = csvData.truth.filter(item => item.kind === 'unique_exact').length;
      const ambiguousRows = csvData.truth.filter(item => item.kind === 'ambiguous_exact_pair').length;
      const allGroundTruthPositives = csvData.truth.filter(item => item.expectedLedgerId !== null).length;
      const coverageAllRows = suggestions / csvData.truth.length;
      const coverageNonAmbiguousRows = suggestionsOnNonAmbiguousRows / (csvData.truth.length - ambiguousRows);
      const ambiguousAbstentionRate = ambiguousRows ? ambiguousRowsAbstained / ambiguousRows : null;
      assert.equal(coverageAllRows, 0.6);
      assert.equal(coverageNonAmbiguousRows, 2 / 3);
      assert.equal(ambiguousAbstentionRate, 1);
      const metrics: Record<string, unknown> = {
        total_statement_rows: csvData.truth.length,
        ground_truth_unique_positive: uniquePositives,
        ground_truth_positive_including_ambiguous: allGroundTruthPositives,
        suggestions,
        correct_suggestions: correct,
        false_suggestions: falseSuggestions,
        suggestion_coverage_all_statement_rows: coverageAllRows,
        suggestion_coverage_non_ambiguous_statement_rows: coverageNonAmbiguousRows,
        ambiguous_rows_abstained: ambiguousRowsAbstained,
        ambiguous_abstention_rate: ambiguousAbstentionRate,
        missing_ledger_lines: Math.floor(rowCount * 0.05),
        extra_statement_lines: csvData.truth.filter(item => item.kind === 'extra_bank_line').length,
        same_amount_wrong_date: csvData.truth.filter(item => item.kind === 'same_amount_wrong_date').length,
        same_date_wrong_amount: csvData.truth.filter(item => item.kind === 'same_date_wrong_amount').length,
        precision: suggestions ? correct / suggestions : null,
        recall_unique_unambiguous: correct / uniquePositives,
        recall_including_ambiguous: correct / allGroundTruthPositives,
        auto_matched_after_import: imported.auto_matched,
        confirmed_matches_after_suggestion: Number((await database.query('SELECT count(*)::text AS count FROM bank_statement_line WHERE household_id=$1 AND matched_ledger_id IS NOT NULL', [household])).rows[0].count),
        page_count_at_200: csvPageCount,
        first_import_ms: Number(importMs.toFixed(2)),
        first_import_rows_per_second: Number((rowCount * 1_000 / importMs).toFixed(2)),
        repeated_import_retry_latency: retryMetrics,
        repeated_import_added_rows: 0,
        invalid_import_added_rows: afterInvalid - beforeInvalid,
      };
      assert.equal(metrics.false_suggestions, 0);
      assert.equal(metrics.confirmed_matches_after_suggestion, 0);
      csvMetrics.push(metrics);
    }

    const performanceRows: { household: string; size: number; periodId: string }[] = [];
    for (const size of [1_000, 10_000, 50_000, 100_000]) {
      const household = `benchmark-${size}`;
      const periodId = randomUUID();
      performanceRows.push({ household, size, periodId });
      await database.query('INSERT INTO ledger_household_lock(household_id) VALUES ($1)', [household]);
      await database.query(`INSERT INTO ledger_entry
        (id,household_id,book,entry_date,type,amount_vnd,ref_type,ref_id,category)
        SELECT
          (substr(md5($1 || ':' || i::text),1,8) || '-' || substr(md5($1 || ':' || i::text),9,4) || '-' ||
           substr(md5($1 || ':' || i::text),13,4) || '-' || substr(md5($1 || ':' || i::text),17,4) || '-' ||
           substr(md5($1 || ':' || i::text),21,12))::uuid,
          $1,'REVENUE'::text,DATE '2026-01-01' + ((i - 1) % 365),
          CASE WHEN i % 2 = 0 THEN 'REVENUE' ELSE 'EXPENSE' END,
          1000 + i,'PERF',i::text,'benchmark'
        FROM generate_series(1,$2::integer) i`, [household, size]);
      await database.query(`INSERT INTO tax_period(id,household_id,label,start_date,end_date,status)
        VALUES ($1,$2,$3,'2026-01-01','2026-12-31','DRAFT')`, [periodId, household, `bench-${size}`]);
      await database.query('ANALYZE ledger_entry');
    }
    const benchmarkResults: Record<string, unknown>[] = [];
    for (const { household, size, periodId } of performanceRows) {
      const ledgerQuery = `SELECT id,book,entry_date::text,type,amount_vnd::float8,ref_type,ref_id,category,note
        FROM ledger_entry WHERE household_id=$1 AND ($2::text IS NULL OR book=$2)
        AND ($3::date IS NULL OR entry_date >= $3) AND ($4::date IS NULL OR entry_date <= $4)
        AND ($5::date IS NULL OR (entry_date,id)>($5::date,$6::uuid))
        ORDER BY entry_date,id LIMIT $7`;
      const currentPlan = await explain(database, ledgerQuery,
        [household, null, '2026-01-01', '2026-12-31', null, null, 51]);
      const simplifiedPlan = await explain(database, `SELECT id,book,entry_date::text,type,amount_vnd::float8,ref_type,ref_id,category,note
        FROM ledger_entry WHERE household_id=$1 AND entry_date >= $2::date AND entry_date <= $3::date
        ORDER BY entry_date,id LIMIT $4`, [household, '2026-01-01', '2026-12-31', 51]);
      const list = await measure(() => ledger.list(household, { from: '2026-01-01', to: '2026-12-31', limit: 50 }));
      const aggregate = await measure(() => summaries.range(household, { from: '2026-01-01', to: '2026-12-31' }));
      const snapshotTiming = await measure(() => periods.prepareSnapshot(household, periodId), 10);
      benchmarkResults.push({ size, ledger_list: list, aggregate, snapshot: snapshotTiming,
        page_explain: {
          current_query: { actual_total_time_ms: currentPlan['Execution Time'], planning_time_ms: currentPlan['Planning Time'], plan: planTree(currentPlan.Plan) },
          simplified_query_candidate: { actual_total_time_ms: simplifiedPlan['Execution Time'], planning_time_ms: simplifiedPlan['Planning Time'], plan: planTree(simplifiedPlan.Plan) },
        } });
    }
    const processUsageEnd = process.resourceUsage();
    console.log(JSON.stringify({ result: 'PASS', database: 'isolated PostgreSQL rehearsal schema', migration,
      csv_reconciliation: csvMetrics, ledger_performance: benchmarkResults,
      runner_process_resources: {
        node_user_cpu_ms: (processUsageEnd.userCPUTime - processUsageStart.userCPUTime) / 1_000,
        node_system_cpu_ms: (processUsageEnd.systemCPUTime - processUsageStart.systemCPUTime) / 1_000,
        node_peak_rss_mb: Number((processUsageEnd.maxRSS / 1_024).toFixed(2)),
        postgres_service_cpu_ram: 'not exposed by this GitHub Actions harness',
      },
      cleanup: 'Owned schema removed on exit; no production database or migrations touched' }, null, 2));
  } finally {
    if (database) await database.onModuleDestroy();
    await fixture.close();
  }
}

void run().catch(error => { console.error(error); process.exitCode = 1; });
