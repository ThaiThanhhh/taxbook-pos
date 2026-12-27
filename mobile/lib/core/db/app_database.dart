import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/db/local_database.dart';
import 'package:dt13_pos/core/db/tables.dart';
import 'package:dt13_pos/core/ports/outbox_queue_entry.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';

part 'app_database.g.dart';

/// Implementation drift (SQLite) của [LocalDatabase], schema v5.
///
/// Executor truyền từ ngoài vào: test dùng `NativeDatabase.memory()`,
/// app sẽ dùng `NativeDatabase(File(...))` khi nối provider (ngoài F01).
///
/// Người gọi phải bọc `insertOrder` + `insertOrderItem` + `insertOutboxEntry`
/// trong một [transaction] và không gọi mạng bên trong. Cột enum được chặn
/// hai lớp: hàm ghi ném [InvalidDbValueException], CHECK constraint chặn cả
/// chỗ ghi thẳng qua `into(...)`.
@DriftDatabase(
  tables: [
    Products,
    Orders,
    OrderItems,
    Outbox,
    DeviceCounters,
    BankMatchOutbox,
  ],
)
class AppDatabase extends _$AppDatabase implements LocalDatabase {
  AppDatabase(super.executor);

  /// v1: F01. v2: F08. v3: F17. v4: F20. v5: bank_match_outbox.
  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _ensureLedgerBankMatchOutbox();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.alterTable(TableMigration(deviceCounters));
      }
      if (from < 3) {
        await m.addColumn(orders, orders.invoiceStatus);
        await m.addColumn(orders, orders.invoiceCode);
        await m.addColumn(orders, orders.lookupUrl);
      }
      if (from < 5) {
        await transaction(() async {
          // The two v4 variants did not add the same columns.
          final orderColumns = await _columnNames('orders');
          if (orderColumns.isNotEmpty) {
            if (!orderColumns.contains('cancel_reason')) {
              await m.addColumn(orders, orders.cancelReason);
            }
            if (!orderColumns.contains('cancel_note')) {
              await m.addColumn(orders, orders.cancelNote);
            }
            if (!orderColumns.contains('cancelled_at')) {
              await m.addColumn(orders, orders.cancelledAt);
            }
          }

          final queueColumns = await _columnNames('bank_match_outbox');
          if (queueColumns.contains('line_id')) {
            await customStatement(
              'ALTER TABLE bank_match_outbox RENAME TO ledger_bank_match_outbox',
            );
          }
          if (queueColumns.isEmpty || queueColumns.contains('line_id')) {
            await m.createTable(bankMatchOutbox);
          }
        });
      }
    },
    beforeOpen: (_) async {
      await _ensureLedgerBankMatchOutbox();
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<Set<String>> _columnNames(String table) async => (await customSelect(
    'PRAGMA table_info($table)',
  ).get()).map((row) => row.read<String>('name')).toSet();

  Future<void> _ensureLedgerBankMatchOutbox() => customStatement('''
    CREATE TABLE IF NOT EXISTS ledger_bank_match_outbox (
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

  /// F20 — ghi nhận hủy đơn vào DB local sau khi server xác nhận.  /// Trả false nếu ID không tồn tại hoặc đã có cancelledAt (không ghi đè).
  Future<bool> markOrderCancelled({
    required String orderId,
    required String cancelReason,
    String? cancelNote,
    required String cancelledAt,
  }) async {
    final changed =
        await (update(
          orders,
        )..where((o) => o.id.equals(orderId) & o.cancelledAt.isNull())).write(
          OrdersCompanion(
            cancelReason: Value(cancelReason),
            cancelNote: Value(cancelNote),
            cancelledAt: Value(cancelledAt),
          ),
        );
    return changed == 1;
  }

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

  /// v5 – ghi một thao tác bank match vào hàng đợi bền.
  /// Trả về `bank_match_outbox.id` tự tăng.
  /// [opType] phải là 'match' hoặc 'unmatch'; state luôn ghi `pending`.
  Future<int> insertBankMatchOutboxEntry(BankMatchOutboxCompanion row) {
    const validOps = {'match', 'unmatch'};
    final op = row.opType.present ? row.opType.value : null;
    if (op == null || !validOps.contains(op)) {
      throw InvalidDbValueException(
        column: 'bank_match_outbox.op_type',
        value: op,
      );
    }
    // Luôn ghi pending, bỏ qua giá trị state caller truyền vào.
    return into(
      bankMatchOutbox,
    ).insert(row.copyWith(state: Value(OutboxState.pending.dbValue)));
  }

  /// F12 – đếm outbox cho banner; phát lại mỗi khi bảng `outbox` đổi.
  /// Chỉ đọc, một câu SELECT, không đụng `orders`.
  Stream<OutboxSummary> watchOutboxSummary({String? salesPattern}) {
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
      'FROM outbox WHERE payload_json ${salesPattern == null ? 'NOT LIKE' : 'LIKE'} ?',
      variables: [
        for (final s in waitingStates) Variable<String>(s.dbValue),
        Variable<String>(OutboxState.failedPermanent.dbValue),
        Variable(salesPattern ?? '{"sandbox_sales_scope":"%'),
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
  Stream<List<OutboxQueueEntry>> watchOutboxQueue({String? salesPattern}) {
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
  AND x.payload_json ${salesPattern == null ? 'NOT LIKE' : 'LIKE'} ?
ORDER BY x.id ASC
''',
      variables: [
        for (final s in states) Variable<String>(s.dbValue),
        Variable(salesPattern ?? '{"sandbox_sales_scope":"%'),
      ],
      readsFrom: {outbox, orders},
    ).watch().map(
      (rows) => [
        for (final row in rows)
          OutboxQueueEntry(
            localSeq: row.read<int>('local_seq'),
            orderId: row.read<String>('order_id'),
            tempNumber: row.read<String>('temp_number'),
            totalVnd: row.read<int>('total_vnd'),
            createdAtUtc: DateTime.parse(
              row.read<String>('created_at'),
            ).toUtc(),
            state: OutboxState.fromDb(row.read<String>('state')),
          ),
      ],
    );
  }
}
