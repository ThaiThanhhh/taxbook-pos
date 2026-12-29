import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/order_history_dao.dart';

final class SavedOrderDetail {
  const SavedOrderDetail({
    required this.order,
    required this.items,
    required this.paymentMethod,
    required this.discountVnd,
    required this.note,
    required this.lastErrorCode,
    required this.invoiceStatus,
    required this.invoiceCode,
    required this.lookupUrl,
    this.cancelNote,
  });

  final OrderHistoryEntry order;
  final List<SavedOrderItem> items;
  final PaymentMethod? paymentMethod;
  final int discountVnd;
  final String? note;
  final String? lastErrorCode;

  /// Null khi chưa có phản hồi. Không suy ra mã hóa đơn từ các trường này.
  final String? invoiceStatus;
  final String? invoiceCode;
  final String? lookupUrl;

  /// Ghi chú hủy từ người dùng. Lấy từ orders.cancel_note.
  final String? cancelNote;
}

final class SavedOrderItem {
  const SavedOrderItem({
    required this.nameSnapshot,
    required this.quantity,
    required this.unitPriceVnd,
    required this.lineDiscountVnd,
    required this.lineTotalVnd,
  });

  final String nameSnapshot;
  final int quantity;
  final int unitPriceVnd;
  final int lineDiscountVnd;
  final int lineTotalVnd;
}

abstract interface class OrderDetailDao {
  /// Phát null nếu ID không có trên máy; phát lại khi trạng thái gửi đổi.
  Stream<SavedOrderDetail?> watchDetail(String orderId);

  /// Chỉ đưa dòng outbox đang lỗi về pending, giữ nguyên số lần đã gửi thử.
  /// Trả false nếu không có dòng thỏa điều kiện (kể cả khi worker đã xử lý).
  Future<bool> queueRetry(String orderId, {required DateTime nowUtc});
}
