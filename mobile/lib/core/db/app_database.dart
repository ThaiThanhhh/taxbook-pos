import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/db/local_database.dart';
import 'package:dt13_pos/core/db/tables.dart';
import 'package:dt13_pos/core/ports/outbox_queue_entry.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';

part 'app_database.g.dart';

/// Implementation drift (SQLite) của [LocalDatabase], schema v4.
///
/// Executor truyền từ ngoài vào: test dùng `NativeDatabase.memory()`,
/// app sẽ dùng `NativeDatabase(File(...))` khi nối provider (ngoài F01).
///
/// Người gọi phải bọc `insertOrder` + `insertOrderItem` + `insertOutboxEntry`
/// trong một [transaction] và không gọi mạng bên trong. Cột enum được chặn
/// hai lớp: hàm ghi ném [InvalidDbValueException], CHECK constraint chặn cả
/// chỗ ghi thẳng qua `into(...)`.
@DriftDatabase(tables: [Products, Orders, OrderItems, Outbox, DeviceCounters])
class AppDatabase extends _$AppDatabase implements LocalDatabase {
  AppDatabase(super.executor);

  /// v1: F01. v2: F08, khóa chính device_counters = (device_prefix, day_key).
  /// v3: F17 thêm ba cột nullable trên orders. v4: durable bank match queue.
  /// Không giữ schemaVersion 2 cho
  /// bước này: máy đã mở ở v2 sẽ không chạy onUpgrade nếu số phiên bản không tăng.
  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createBankMatchOutbox();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Dựng lại bảng theo khóa mới rồi chép hàng cũ sang. Hàng v1 đã duy
        // nhất theo device_prefix nên chắc chắn duy nhất theo cặp khóa mới.
        await m.alterTable(TableMigration(deviceCounters));
      }
      if (from < 3) {
        // Chỉ ADD COLUMN. Không dựng lại orders, không điền mã hóa đơn.
        await m.addColumn(orders, orders.invoiceStatus);
        await m.addColumn(orders, orders.invoiceCode);
        await m.addColumn(orders, orders.lookupUrl);
      }
      if (from < 4) await _createBankMatchOutbox();
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

  Future<void> _createBankMatchOutbox() => customStatement('''
    CREATE TABLE IF NOT EXISTS bank_match_outbox (
      idempotency_key TEXT PRIMARY KEY NOT NULL,
      line_id TEXT NOT NULL,
      payload_json TEXT NOT NULL,
      state TEXT NOT NULL CHECK (state IN ('PENDING', 'CONFLICT')),
      created_at TEXT NOT NULL,
      last_error_code TEXT
    )
  ''');

  /// drift mở DB lười ở truy vấn đầu tiên; gọi sớm để lỗi mở/migration
  /// lộ ra lúc khởi động chứ không phải lúc đang bán hàng.
  @override
  Future<void> open() => customSelect('SELECT 1').get();

  Future<void> insertOrder(OrdersCompanion row) async {
    if (row.paymentMethod.present) {
      requireValidPaymentMethod(row.paymentMethod.value);
    }
    await into(orders).insert(row);
  }

  Future<void> insertOrderItem(OrderItemsCompanion row) async {
    await into(orderItems).insert(row);
  }

  /// Trả về `outbox.id` tự tăng.
  Future<int> insertOutboxEntry(OutboxCompanion row) async {
    if (!row.state.present) {
      throw const InvalidDbValueException(
        column: OutboxState.column,
        value: null,
      );
    }
    requireValidOutboxState(row.state.value);
    return into(outbox).insert(row);
  }

  /// F12 – đếm outbox cho banner; phát lại mỗi khi bảng `outbox` đổi.
  /// Chỉ đọc, một câu SELECT, không đụng `orders`.
  Stream<OutboxSummary> watchOutboxSummary() {
    final waitingStates = [
      OutboxState.pending,
      OutboxState.sending,
      OutboxState.failedRetryable,
    ];
    final placeholders = List.filled(waitingStates.length, '?').join(', ');
    return customSelect(
      'SELECT '
      'COALESCE(SUM(CASE WHEN state IN ($placeholders) THEN 1 ELSE 0 END), 0) '
      'AS waiting, '
      'COALESCE(SUM(CASE WHEN state = ? THEN 1 ELSE 0 END), 0) '
      'AS needs_review '
      'FROM outbox',
      variables: [
        for (final s in waitingStates) Variable<String>(s.dbValue),
        Variable<String>(OutboxState.failedPermanent.dbValue),
      ],
      readsFrom: {outbox},
    ).watchSingle().map(
      (row) => OutboxSummary(
        waiting: row.read<int>('waiting'),
        needsReview: row.read<int>('needs_review'),
      ),
    );
  }

  /// F18 – danh sách đơn chờ gửi / lỗi để hiện trên màn trạng thái đồng bộ.
  ///
  /// State ∈ {pending, sending, failed_retryable, failed_permanent}, sắp theo
  /// `outbox.id` ASC (local_seq). Join `orders` để lấy mã phiếu, tổng, giờ tạo.
  Stream<List<OutboxQueueEntry>> watchOutboxQueue() {
    const states = [
      OutboxState.pending,
      OutboxState.sending,
      OutboxState.failedRetryable,
      OutboxState.failedPermanent,
    ];
    final placeholders = List.filled(states.length, '?').join(', ');
    return customSelect(
      '''
SELECT x.id AS local_seq,
       o.id AS order_id,
       o.temp_number,
       o.total_vnd,
       o.created_at,
       x.state
FROM outbox AS x
INNER JOIN orders AS o ON o.idempotency_key = x.idempotency_key
WHERE x.state IN ($placeholders)
ORDER BY x.id ASC
''',
      variables: [for (final s in states) Variable<String>(s.dbValue)],
      readsFrom: {outbox, orders},
    ).watch().map(
      (rows) => [
        for (final row in rows)
          OutboxQueueEntry(
            localSeq: row.read<int>('local_seq'),
            orderId: row.read<String>('order_id'),
            tempNumber: row.read<String>('temp_number'),
            totalVnd: row.read<int>('total_vnd'),
            createdAtUtc: DateTime.parse(row.read<String>('created_at')).toUtc(),
            state: OutboxState.fromDb(row.read<String>('state')),
          ),
      ],
    );
  }
}
