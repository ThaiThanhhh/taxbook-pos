import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';

final class DriftOrderHistoryDao implements OrderHistoryDao {
  const DriftOrderHistoryDao(this._db, {String? salesPattern})
    : _salesPattern = salesPattern;

  final AppDatabase _db;
  final String? _salesPattern;

  @override
  Stream<OrderHistoryPage> watchPage({
    required int limit,
    required int offset,
    OrderHistoryFilter filter = noOrderHistoryFilter,
  }) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit', 'Phải lớn hơn 0');
    RangeError.checkNotNegative(offset, 'offset');

    final variables = <Variable<Object>>[
      Variable<int>(limit),
      Variable<int>(offset),
    ];
    String bindText(String value) {
      variables.add(Variable<String>(value));
      return '?${variables.length}';
    }

    final conditions = <String>[];
    final scope = _salesPattern;
    conditions.add(
      scope == null
          ? "COALESCE(latest.payload_json,'') NOT LIKE ${bindText('{"sandbox_sales_scope":"%')}"
          : 'latest.payload_json LIKE ${bindText(scope)}',
    );
    final (fromVn: from, throughVn: through, :status) = filter.options;
    if (from != null) {
      conditions.add(
        'substr(o.created_at, 1, 19) >= ${bindText(_utcBoundary(from))}',
      );
    }
    if (through != null) {
      conditions.add(
        'substr(o.created_at, 1, 19) < ${bindText(_utcBoundary(through, nextDay: true))}',
      );
    }
    if (status != null) {
      final states = OutboxState.values.where(
        (state) => OrderHistoryStatus.fromOutbox(state) == status,
      );
      final placeholders = states
          .map((state) => bindText(state.dbValue))
          .join(', ');
      final matches = 'latest.state IN ($placeholders)';
      conditions.add(
        status == OrderHistoryStatus.fromOutbox(null)
            ? '($matches OR latest.state IS NULL)'
            : matches,
      );
    }
    final code = filter.code.trim();
    if (code.isNotEmpty) {
      // Mã phiếu là ASCII. INSTR tìm chuỗi con nguyên văn, kể cả % và _.
      conditions.add(
        'instr(lower(o.temp_number), lower(${bindText(code)})) > 0',
      );
    }
    final where = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';

    // id outbox tự tăng: dòng được thêm sau cùng là mới nhất. Schema hiện
    // giữ một dòng/key và worker chỉ cập nhật trạng thái trên dòng đó.
    // Chuẩn hóa phần lẻ về 6 chữ số khi sắp xếp, không sửa created_at gốc.
    return _db
        .customSelect(
          '''
WITH matching AS (
  SELECT o.id, o.temp_number, o.total_vnd, o.created_at, latest.state,
         o.cancel_reason, o.cancelled_at
  FROM orders AS o
  LEFT JOIN outbox AS latest ON latest.id = (
    SELECT entry.id
    FROM outbox AS entry
    WHERE entry.idempotency_key = o.idempotency_key
    ORDER BY entry.id DESC
    LIMIT 1
  )
  $where
)
SELECT id, temp_number, total_vnd, created_at, state,
       cancel_reason, cancelled_at,
       EXISTS(SELECT 1 FROM matching LIMIT 1 OFFSET (?1 + ?2)) AS has_more
FROM matching
ORDER BY substr(created_at, 1, 19) DESC,
         substr(rtrim(substr(created_at, 21), 'Z') || '000000', 1, 6) DESC,
         id DESC
LIMIT ?1 OFFSET ?2
''',
          variables: variables,
          readsFrom: {_db.orders, _db.outbox},
        )
        .watch()
        .map(
          (rows) => OrderHistoryPage(
            entries: List.unmodifiable(rows.map(_readEntry)),
            hasMore: rows.isNotEmpty && rows.first.read<bool>('has_more'),
          ),
        );
  }

  static String _utcBoundary(DateTime calendarDay, {bool nextDay = false}) {
    // Mốc đầu ngày VN chính xác đến giây; so sánh 19 ký tự đầu của ISO UTC
    // để .000Z, .000001Z và Z ở mốc biên không bị phân loại sai.
    return DateTime.utc(
      calendarDay.year,
      calendarDay.month,
      calendarDay.day + (nextDay ? 1 : 0),
    ).subtract(kVietnamUtcOffset).toIso8601String().substring(0, 19);
  }

  static OrderHistoryEntry _readEntry(QueryRow row) {
    final state = row.readNullable<String>('state');
    final cancelledAt = row.readNullable<String>('cancelled_at');
    return OrderHistoryEntry(
      id: row.read<String>('id'),
      tempNumber: row.read<String>('temp_number'),
      totalVnd: row.read<int>('total_vnd'),
      createdAtUtc: DateTime.parse(row.read<String>('created_at')).toUtc(),
      outboxState: state == null ? null : OutboxState.fromDb(state),
      cancelReason: CancelReason.tryFromApiValue(
        row.readNullable<String>('cancel_reason'),
      ),
      cancelledAt: cancelledAt == null
          ? null
          : DateTime.parse(cancelledAt).toUtc(),
    );
  }
}
