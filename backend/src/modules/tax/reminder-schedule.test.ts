import { test } from 'node:test';
import assert from 'node:assert/strict';
import { daysBetween, reminderDate } from './reminder-schedule';

test('reminder offsets are calendar days across month end, quarter end, year end, and leap day', () => {
  assert.equal(reminderDate('2027-03-01', 1), '2027-02-28');
  assert.equal(reminderDate('2027-04-01', 1), '2027-03-31');
  assert.equal(reminderDate('2027-01-01', 1), '2026-12-31');
  assert.equal(reminderDate('2024-03-01', 1), '2024-02-29');
  assert.equal(daysBetween('2024-02-29', '2024-03-01'), 1);
});

test('explicit holiday adjustment skips configured holidays and weekends in chosen direction', () => {
  assert.equal(reminderDate('2027-01-12', 0, ['2027-01-12', '2027-01-13'], 'NEXT_CONFIGURED_BUSINESS_DAY'), '2027-01-14');
  assert.equal(reminderDate('2027-01-10', 0, [], 'PREVIOUS_CONFIGURED_BUSINESS_DAY'), '2027-01-08');
  assert.equal(reminderDate('2027-01-12', 0, ['2027-01-12'], 'NONE'), '2027-01-12');
});

test('invalid calendar dates and reminder lead times are rejected', () => {
  assert.throws(() => reminderDate('2027-02-29', 1), /Invalid calendar date/);
  assert.throws(() => reminderDate('2027-01-01', -1), /daysBefore/);
});
