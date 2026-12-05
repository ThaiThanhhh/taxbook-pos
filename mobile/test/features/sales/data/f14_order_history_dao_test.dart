import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/features/sales/data/drift_order_history_dao.dart';
import 'package:flutter_test/flutter_test.dart';

String _key(int n) =>
    '019a0000-0000-7000-8000-${n.toString().padLeft(12, '0')}';

OrdersCompanion _order(int n, String createdAt) => OrdersCompanion.insert(
  id: 'order-${n.toString().padLeft(2, '0')}',
  idempotencyKey: _key(n),
  tempNumber: 'DEV-261124-$n',
  totalVnd: 42000,
  createdAt: createdAt,
  devicePrefix: 'DEV',
);

void main() {
  late AppDatabase db;
  late DriftOrderHistoryDao dao;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    dao = DriftOrderHistoryDao(db);
  });

  test('f14_sql_page: limit, offset và thứ tự ổn định khi trùng giờ', () async {
    const createdAt = '2026-11-23T17:00:00Z';
    await db.transaction(() async {
      for (var n = 1; n <= 31; n++) {
        await db.insertOrder(_order(n, createdAt));
      }
    });

    final first = await dao.watchPage(limit: 30, offset: 0).first;
    final next = await dao.watchPage(limit: 30, offset: 30).first;
    final exact = await dao.watchPage(limit: 1, offset: 30).first;
    final empty = await dao.watchPage(limit: 30, offset: 31).first;
    expect(first.hasMore, isTrue);
    expect(first.entries.map((entry) => entry.id), [
      for (var n = 31; n >= 2; n--) 'order-${n.toString().padLeft(2, '0')}',
    ]);
    expect(next.entries.single.id, 'order-01');
    expect(next.entries.single.createdAtUtc, DateTime.parse(createdAt));
    expect(next.entries.single.createdAtUtc.isUtc, isTrue);
    expect(next.hasMore, isFalse);
    expect(exact.hasMore, isFalse);
    expect(empty.entries, isEmpty);
    expect(empty.hasMore, isFalse);
  });

  test('f14_sql_order: phần lẻ ISO có độ dài khác nhau', () async {
    await db.insertOrder(_order(1, '2026-11-23T17:00:00.123001Z'));
    await db.insertOrder(_order(2, '2026-11-23T17:00:00.123Z'));
    await db.insertOrder(_order(3, '2026-11-23T17:00:00Z'));

    final page = await dao.watchPage(limit: 3, offset: 0).first;
    expect(page.entries.map((entry) => entry.id), [
      'order-01',
      'order-02',
      'order-03',
    ]);
  });

  test(
    'f14_sql_join: lấy trạng thái hiện tại theo key, không mất đơn thiếu outbox',
    () async {
      const createdAt = '2026-11-23T16:30:00Z';
      await db.transaction(() async {
        await db.insertOrder(_order(1, createdAt));
        await db.insertOrder(_order(2, '2026-11-23T17:00:00Z'));
        await db.insertOutboxEntry(
          OutboxCompanion.insert(
            idempotencyKey: _key(1),
            payloadJson: '{}',
            state: OutboxState.pending.dbValue,
            createdAt: createdAt,
            updatedAt: createdAt,
          ),
        );
      });

      final page = dao.watchPage(limit: 30, offset: 0);
      await for (final result in page) {
        final entries = result.entries;
        expect(entries, hasLength(2));
        expect(entries.first.id, 'order-02');
        expect(entries.first.outboxState, isNull);
        expect(entries.last.id, 'order-01');
        expect(entries.last.totalVnd, 42000);
        if (entries.last.outboxState == OutboxState.done) break;

        expect(entries.last.outboxState, OutboxState.pending);
        await (db.update(db.outbox)
              ..where((row) => row.idempotencyKey.equals(_key(1))))
            .write(OutboxCompanion(state: Value(OutboxState.done.dbValue)));
      }
    },
  );
}
