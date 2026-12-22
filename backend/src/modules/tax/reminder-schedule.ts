const DAY_MS = 86_400_000;

function parseDay(value: string): number {
  const timestamp = Date.parse(`${value}T00:00:00.000Z`);
  if (!Number.isFinite(timestamp) || new Date(timestamp).toISOString().slice(0, 10) !== value) {
    throw new RangeError(`Invalid calendar date: ${value}`);
  }
  return timestamp;
}

function toDate(timestamp: number): string {
  return new Date(timestamp).toISOString().slice(0, 10);
}

export function reminderDate(dueOn: string, daysBefore: number, holidays: readonly string[] = [], adjustment: 'NONE' | 'NEXT_CONFIGURED_BUSINESS_DAY' | 'PREVIOUS_CONFIGURED_BUSINESS_DAY' = 'NONE'): string {
  if (!Number.isInteger(daysBefore) || daysBefore < 0 || daysBefore > 90) throw new RangeError('daysBefore must be an integer between 0 and 90');
  const holidaySet = new Set(holidays);
  for (const holiday of holidaySet) parseDay(holiday);
  let candidate = parseDay(dueOn) - daysBefore * DAY_MS;
  if (adjustment !== 'NONE') {
    const direction = adjustment === 'NEXT_CONFIGURED_BUSINESS_DAY' ? 1 : -1;
    for (let attempts = 0; attempts < 367; attempts += 1) {
      const value = toDate(candidate);
      const weekday = new Date(candidate).getUTCDay();
      if (weekday !== 0 && weekday !== 6 && !holidaySet.has(value)) return value;
      candidate += direction * DAY_MS;
    }
    throw new RangeError('No configured business day found within one year');
  }
  return toDate(candidate);
}

export function daysBetween(start: string, end: string): number {
  return (parseDay(end) - parseDay(start)) / DAY_MS;
}
