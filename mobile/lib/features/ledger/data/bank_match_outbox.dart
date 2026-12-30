import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';

class BankMatchAction {
  const BankMatchAction({
    required this.idempotencyKey,
    required this.lineId,
    required this.payloadJson,
  });

  final String idempotencyKey;
  final String lineId;
  final String payloadJson;
}

/// Durable local queue. Each account already has an isolated SQLite file.
class BankMatchOutbox {
  BankMatchOutbox(this._db);

  final AppDatabase _db;

  Future<void> enqueue({
    required String idempotencyKey,
    required String lineId,
    required String payloadJson,
    required String createdAt,
  }) async {
    await _db.transaction(() async {
      final existing = await _db
          .customSelect(
            'SELECT line_id, payload_json FROM ledger_bank_match_outbox '
            'WHERE idempotency_key = ?',
            variables: [Variable<String>(idempotencyKey)],
          )
          .getSingleOrNull();
      if (existing != null) {
        if (existing.read<String>('line_id') != lineId ||
            existing.read<String>('payload_json') != payloadJson) {
          throw StateError(
            'Idempotency key was reused for another bank action.',
          );
        }
        return;
      }
      await _db.customStatement(
        'INSERT INTO ledger_bank_match_outbox '
        '(idempotency_key, line_id, payload_json, state, created_at) '
        "VALUES (?, ?, ?, 'PENDING', ?)",
        [idempotencyKey, lineId, payloadJson, createdAt],
      );
    });
  }

  Future<List<BankMatchAction>> takePending({int limit = 50}) async {
    final rows = await _db
        .customSelect(
          "SELECT idempotency_key, line_id, payload_json FROM ledger_bank_match_outbox "
          "WHERE state = 'PENDING' ORDER BY created_at, idempotency_key LIMIT ?",
          variables: [Variable<int>(limit)],
        )
        .get();
    return rows
        .map(
          (row) => BankMatchAction(
            idempotencyKey: row.read<String>('idempotency_key'),
            lineId: row.read<String>('line_id'),
            payloadJson: row.read<String>('payload_json'),
          ),
        )
        .toList(growable: false);
  }

  Future<void> markDone(String idempotencyKey) => _db.customStatement(
    'DELETE FROM ledger_bank_match_outbox WHERE idempotency_key = ?',
    [idempotencyKey],
  );

  Future<void> markConflict(
    String idempotencyKey,
    String errorCode,
  ) => _db.customStatement(
    "UPDATE ledger_bank_match_outbox SET state = 'CONFLICT', last_error_code = ? "
    'WHERE idempotency_key = ?',
    [errorCode, idempotencyKey],
  );

  Future<int> pendingCount() async {
    final row = await _db
        .customSelect(
          "SELECT COUNT(*) AS count FROM ledger_bank_match_outbox WHERE state = 'PENDING'",
        )
        .getSingle();
    return row.read<int>('count');
  }
}
