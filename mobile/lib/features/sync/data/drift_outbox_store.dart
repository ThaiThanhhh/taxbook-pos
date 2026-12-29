import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/features/sync/domain/outbox_store.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_queue.dart';

/// [OutboxStore] trên bảng `outbox` (drift).
///
/// Chỉ sửa bảng `outbox`; không đụng `orders` / `order_items` (đơn đã lưu
/// không UPDATE). Mỗi lệnh ghi có điều kiện trạng thái nguồn, nên một mục
/// không thể nhảy sai bước dù có hai nơi cùng ghi.
final class DriftOutboxStore implements OutboxStore {
  const DriftOutboxStore(this._db, {String? salesScope})
    : _salesScope = salesScope;

  final AppDatabase _db;
  final String? _salesScope;

  Expression<bool> _eligible($OutboxTable row) {
    final scope = _salesScope;
    return scope == null
        ? row.payloadJson.like('$sandboxSalesPrefix%').not()
        : row.payloadJson.like('$sandboxSalesPrefix$scope",%');
  }

  @override
  Future<int> reclaimStaleSending({
    required DateTime updatedBeforeUtc,
    required DateTime nowUtc,
  }) =>
      (_db.update(_db.outbox)..where(
            (o) =>
                _eligible(o) &
                o.state.equals(OutboxState.sending.dbValue) &
                o.updatedAt.isSmallerThanValue(outboxIso(updatedBeforeUtc)),
          ))
          .write(
            OutboxCompanion(
              state: Value(OutboxState.pending.dbValue),
              lastErrorCode: const Value('stale_sending'),
              updatedAt: Value(outboxIso(nowUtc)),
            ),
          );

  @override
  Future<int> releaseDueRetries({required DateTime nowUtc}) {
    final now = outboxIso(nowUtc);
    return (_db.update(_db.outbox)..where(
          (o) =>
              _eligible(o) &
              o.state.equals(OutboxState.failedRetryable.dbValue) &
              (o.nextAttemptAt.isNull() |
                  o.nextAttemptAt.isSmallerOrEqualValue(now)),
        ))
        .write(
          OutboxCompanion(
            state: Value(OutboxState.pending.dbValue),
            nextAttemptAt: const Value(null),
            updatedAt: Value(now),
          ),
        );
  }

  @override
  Future<List<OutboxItem>> takePending({required int limit}) async {
    final rows =
        await (_db.select(_db.outbox)
              ..where(
                (o) =>
                    _eligible(o) & o.state.equals(OutboxState.pending.dbValue),
              )
              ..orderBy([
                (o) => OrderingTerm.asc(o.createdAt),
                (o) => OrderingTerm.asc(o.id),
              ])
              ..limit(limit))
            .get();
    return [
      for (final row in rows)
        OutboxItem(
          id: row.id,
          idempotencyKey: row.idempotencyKey,
          payloadJson: row.payloadJson,
          attemptCount: row.attemptCount,
        ),
    ];
  }

  @override
  Future<bool> markSending(int id, {required DateTime nowUtc}) async {
    final changed =
        await (_db.update(_db.outbox)..where(
              (o) =>
                  _eligible(o) &
                  o.id.equals(id) &
                  o.state.equals(OutboxState.pending.dbValue),
            ))
            .write(
              OutboxCompanion(
                state: Value(OutboxState.sending.dbValue),
                updatedAt: Value(outboxIso(nowUtc)),
              ),
            );
    return changed == 1;
  }

  @override
  Future<void> recordResult(int id, OutboxResult result) async {
    if (result.state == OutboxState.pending ||
        result.state == OutboxState.sending) {
      throw InvalidDbValueException(
        column: OutboxState.column,
        value: result.state.dbValue,
      );
    }
    final next = result.nextAttemptAtUtc;
    await (_db.update(_db.outbox)..where(
          (o) =>
              _eligible(o) &
              o.id.equals(id) &
              o.state.equals(OutboxState.sending.dbValue),
        ))
        .write(
          OutboxCompanion(
            state: Value(result.state.dbValue),
            attemptCount: Value(result.attemptCount),
            nextAttemptAt: Value(next == null ? null : outboxIso(next)),
            lastErrorCode: Value(result.errorCode),
            updatedAt: Value(outboxIso(result.updatedAtUtc)),
          ),
        );
  }
}

/// ISO-8601 UTC cắt về mili-giây, ví dụ `2026-11-24T03:00:02.417Z`.
///
/// Mọi mốc do sync ghi đều cùng độ dài nên so sánh chuỗi trong SQL đúng
/// thứ tự thời gian.
String outboxIso(DateTime instant) => DateTime.fromMillisecondsSinceEpoch(
  instant.millisecondsSinceEpoch,
  isUtc: true,
).toIso8601String();
