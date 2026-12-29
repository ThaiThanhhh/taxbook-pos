import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/order_detail_dao.dart';
import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';

final class DriftOrderDetailDao implements OrderDetailDao {
  const DriftOrderDetailDao(this._db, {String? salesPattern})
    : _salesPattern = salesPattern;

  final AppDatabase _db;
  final String? _salesPattern;

  @override
  Stream<SavedOrderDetail?> watchDetail(String orderId) {
    final orders = _db.orders;
    final items = _db.orderItems;
    final outbox = _db.outbox;
    // Một truy vấn nhất quán. LEFT JOIN giữ đơn kể cả khi thiếu dòng hàng
    // hoặc outbox; không đọc bảng products vì tên/giá đã chụp lúc bán.
    final query =
        _db.select(orders).join([
            leftOuterJoin(items, items.orderId.equalsExp(orders.id)),
            leftOuterJoin(
              outbox,
              outbox.idempotencyKey.equalsExp(orders.idempotencyKey),
            ),
          ])
          ..where(
            orders.id.equals(orderId) &
                (_salesPattern == null
                    ? outbox.payloadJson
                              .like('{"sandbox_sales_scope":"%')
                              .not() |
                          outbox.id.isNull()
                    : outbox.payloadJson.like(_salesPattern)),
          )
          ..orderBy([OrderingTerm.asc(items.id)]);

    return query.watch().map((rows) {
      if (rows.isEmpty) return null;
      final order = rows.first.readTable(orders);
      final entry = rows.first.readTableOrNull(outbox);
      final cancelledAt = order.cancelledAt;
      return SavedOrderDetail(
        order: OrderHistoryEntry(
          id: order.id,
          tempNumber: order.tempNumber,
          totalVnd: order.totalVnd,
          createdAtUtc: DateTime.parse(order.createdAt).toUtc(),
          outboxState: entry == null ? null : OutboxState.fromDb(entry.state),
          cancelReason: CancelReason.tryFromApiValue(order.cancelReason),
          cancelledAt: cancelledAt == null
              ? null
              : DateTime.parse(cancelledAt).toUtc(),
        ),
        items: List.unmodifiable(
          rows
              .map((row) => row.readTableOrNull(items))
              .nonNulls
              .map(
                (item) => SavedOrderItem(
                  nameSnapshot: item.nameSnapshot,
                  quantity: item.quantity,
                  unitPriceVnd: item.unitPriceVnd,
                  lineDiscountVnd: item.lineDiscountVnd,
                  lineTotalVnd: item.lineTotalVnd,
                ),
              ),
        ),
        paymentMethod: PaymentMethod.fromDb(order.paymentMethod),
        discountVnd: order.discountVnd,
        note: order.note,
        lastErrorCode: entry?.lastErrorCode,
        invoiceStatus: order.invoiceStatus,
        invoiceCode: order.invoiceCode,
        lookupUrl: order.lookupUrl,
        cancelNote: order.cancelNote,
      );
    });
  }

  @override
  Future<bool> queueRetry(String orderId, {required DateTime nowUtc}) async {
    final orders = _db.orders;
    final orderKey = _db.selectOnly(orders)
      ..addColumns([orders.idempotencyKey])
      ..where(orders.id.equals(orderId));
    // Cùng định dạng UTC chính xác tới mili-giây như worker.
    final updatedAt = DateTime.fromMillisecondsSinceEpoch(
      nowUtc.millisecondsSinceEpoch,
      isUtc: true,
    ).toIso8601String();
    // Một UPDATE có điều kiện: nếu worker đã đổi trạng thái, không ghi đè.
    // Giữ attempt_count để lần gửi kế tiếp tiếp tục đếm; không ghi key hay
    // payload, không tạo dòng mới và không sửa orders / order_items.
    final changed =
        await (_db.update(_db.outbox)..where(
              (entry) =>
                  entry.idempotencyKey.isInQuery(orderKey) &
                  (_salesPattern == null
                      ? entry.payloadJson
                            .like('{"sandbox_sales_scope":"%')
                            .not()
                      : entry.payloadJson.like(_salesPattern)) &
                  entry.state.isIn([
                    OutboxState.failedRetryable.dbValue,
                    if (_salesPattern == null)
                      OutboxState.failedPermanent.dbValue,
                  ]),
            ))
            .write(
              OutboxCompanion(
                state: Value(OutboxState.pending.dbValue),
                nextAttemptAt: const Value(null),
                updatedAt: Value(updatedAt),
              ),
            );
    return changed == 1;
  }
}
