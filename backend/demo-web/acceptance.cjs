const assert = require('node:assert/strict');

async function verify(test, number) {
  const action = (name, payload) => test.act(name, payload);
  const sale = () => action('sale', { amount: 150000, fixture: true });
  const cases = {
    1: async () => {
      const posted = await action('sale', { amount: 43210 });
      const cancelled = await action('cancel', { id: posted.sale_id });
      const amounts = cancelled.entries.filter(row => row.type === 'REVENUE').map(row => row.amount_vnd);
      assert.deepEqual(amounts, [43210,-43210]);
      return { amounts };
    },
    2: async () => { await sale(); return action('duplicate'); },
    3: async () => { await sale(); return test.ledgerProof(); },
    4: async () => action('expense', { input: { date: '2026-10-30', amount_vnd: 27001, category: 'supplies', vendor: 'Demo' } }),
    5: async () => ({ draft: await action('ocr'), confirmed: await action('confirm'), replay: await action('confirm') }),
    6: async () => {
      await sale();
      const imported = await action('import');
      assert.equal(imported.first.imported, 1);
      const matched = await action('match');
      const unmatched = await action('match', { id: matched.id, unmatch: true });
      return { imported, matched: matched.status, unmatched: unmatched.status };
    },
    7: async () => {
      await sale();
      await action('expense');
      const { totals, day, month } = await test.state({ from: '2026-10-30', to: '2026-10-30' });
      assert.deepEqual(totals, { revenue_vnd: 150000, expense_vnd: 20000, entry_count: 2 });
      assert.deepEqual(day.items[0], { bucket: '2026-10-30', ...totals });
      assert.deepEqual(month.items[0], { bucket: '2026-10', ...totals });
      return { totals, day: day.items, month: month.items };
    },
    8: async () => {
      await sale();
      const first = await action('snapshot');
      assert.equal(first.id, (await action('snapshot')).id);
      const read = await action('reload');
      assert.equal(read.snapshot.status, 'DRAFT');
      return read;
    },
    9: async () => {
      await action('expense');
      await action('snapshot');
      const fresh = await action('check');
      await action('edit');
      const stale = await action('check');
      assert.equal(fresh.stale, false);
      assert.equal(stale.stale, true);
      assert.deepEqual(stale.stale_reasons, ['LEDGER_REVISION_CHANGED']);
      assert.deepEqual(stale.totals, fresh.totals);
      return { fresh: fresh.stale, stale: stale.stale, before: fresh.source_revision,
        after: stale.current_source_revision, reasons: stale.stale_reasons, totals: stale.totals };
    },
    10: async () => {
      await action('expense');
      await action('snapshot');
      await action('edit');
      const result = await action('isolation');
      assert.equal(result.household_a_stale, true);
      assert.equal(result.household_b_stale, false);
      const other = await test.state(undefined, { household: 'demo-b' });
      assert.ok(other.ledger.length > 0);
      assert.ok(other.ledger.every(row => row.ref_id === 'demo-sale'));
      return result;
    },
    11: () => test.run(),
    12: async () => {
      const posted = await action('sale', { amount: 100000, cash: 40000, transfer: 60000, sector: 'SERVICE', profile: 'rice' });
      const before = (await test.state()).totals;
      const refunded = await action('refund', { id: posted.sale_id, amount_vnd: 40000 });
      assert.equal(refunded.duplicate, false);
      assert.equal(refunded.amount_vnd, 40000);
      assert.equal(refunded.totals.revenue_vnd, before.revenue_vnd - 40000);
      const rows = (await test.state()).ledger;
      assert.ok(rows.some(row => row.ref_type === 'SALE_REFUND_SECTOR:SERVICE' && row.amount_vnd === -40000));
      assert.ok(rows.some(row => row.ref_type === 'SALE_REFUND_PAYMENT' && row.type === 'CASH' && row.amount_vnd === -40000));
      assert.ok(rows.some(row => (row.ref_type === 'SALE' || row.ref_type === 'SALE_SECTOR:SERVICE') && row.amount_vnd === 100000));
      return { refund_vnd: refunded.amount_vnd, revenue_after_vnd: refunded.totals.revenue_vnd,
        original_preserved: true, payout_method: 'CASH' };
    },
  };
  return cases[number]();
}

module.exports = { verify };
