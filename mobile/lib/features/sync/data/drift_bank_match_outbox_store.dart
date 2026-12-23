import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/features/sync/data/drift_outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/outbox_store.dart';

/// [OutboxStore] trên bảng `bank_match_outbox` (drift).
///
/// Cùng interface với [DriftOutboxStore]; [OutboxWorker] tái dùng mà không
/// biết bảng nào bên dưới. Logic state machine giống hệt; chỉ trỏ bảng khác.
final class DriftBankMatchOutboxStore implements OutboxStore {
  const DriftBankMatchOutboxStore(this._db);

  final AppDatabase _db;

  @override
  Future<int> reclaimStaleSending({
    required DateTime updatedBeforeUtc,
    required DateTime nowUtc,
  }) =>
      (_db.update(_db.bankMatchOutbox)
            ..where(
              (o) =>
                  o.state.equals(OutboxState.sending.dbValue) &
                  o.updatedAt.isSmallerThanValue(outboxIso(updatedBeforeUtc)),
            ))
          .write(
            BankMatchOutboxCompanion(
              state: Value(OutboxState.pending.dbValue),
              lastErrorCode: const Value('stale_sending'),
              updatedAt: Value(outboxIso(nowUtc)),
            ),
          );

  @override
  Future<int> releaseDueRetries({required DateTime nowUtc}) {
    final now = outboxIso(nowUtc);
    return (_db.update(_db.bankMatchOutbox)
          ..where(
            (o) =>
                o.state.equals(OutboxState.failedRetryable.dbValue) &
                (o.nextAttemptAt.isNull() |
                    o.nextAttemptAt.isSmallerOrEqualValue(now)),
          ))
        .write(
          BankMatchOutboxCompanion(
            state: Value(OutboxState.pending.dbValue),
            nextAttemptAt: const Value(null),
            updatedAt: Value(now),
          ),
        );
  }

  @override
  Future<List<OutboxItem>> takePending({required int limit}) async {
    final rows =
        await (_db.select(_db.bankMatchOutbox)
              ..where((o) => o.state.equals(OutboxState.pending.dbValue))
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
          // Encode opType vào payloadJson nếu Dio impl không đọc bảng trực tiếp.
          // Impl hiện tại truyền payload thẳng; opType được ghi trong payload
          // hoặc được Dio impl đọc từ hàng riêng. Giữ payloadJson gốc.
          payloadJson: row.payloadJson,
          attemptCount: row.attemptCount,
        ),
    ];
  }

  @override
  Future<bool> markSending(int id, {required DateTime nowUtc}) async {
    final changed =
        await (_db.update(_db.bankMatchOutbox)
              ..where(
                (o) =>
                    o.id.equals(id) &
                    o.state.equals(OutboxState.pending.dbValue),
              ))
            .write(
              BankMatchOutboxCompanion(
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
    await (_db.update(_db.bankMatchOutbox)
          ..where(
            (o) =>
                o.id.equals(id) & o.state.equals(OutboxState.sending.dbValue),
          ))
        .write(
          BankMatchOutboxCompanion(
            state: Value(result.state.dbValue),
            attemptCount: Value(result.attemptCount),
            nextAttemptAt: Value(next == null ? null : outboxIso(next)),
            lastErrorCode: Value(result.errorCode),
            updatedAt: Value(outboxIso(result.updatedAtUtc)),
          ),
        );
  }
}
