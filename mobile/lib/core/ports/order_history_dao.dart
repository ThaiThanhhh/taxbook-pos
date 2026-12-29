import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';

/// Một đơn đã lưu trên máy, kèm trạng thái gửi hiện tại (nếu có outbox).
final class OrderHistoryEntry {
  const OrderHistoryEntry({
    required this.id,
    required this.tempNumber,
    required this.totalVnd,
    required this.createdAtUtc,
    required this.outboxState,
    this.cancelReason,
    this.cancelledAt,
  });

  final String id;
  final String tempNumber;
  final int totalVnd;
  final DateTime createdAtUtc;
  final OutboxState? outboxState;

  /// Null = chưa hủy.
  final CancelReason? cancelReason;

  /// Thời điểm ghi nhận hủy trên máy (UTC). Null = chưa hủy.
  final DateTime? cancelledAt;

  bool get isCancelled => cancelledAt != null;
}

final class OrderHistoryPage {
  const OrderHistoryPage({required this.entries, required this.hasMore});

  final List<OrderHistoryEntry> entries;
  final bool hasMore;
}

/// Cùng một cách phân loại cho chip và bộ lọc. Đơn thiếu outbox hiện là lỗi.
enum OrderHistoryStatus {
  synced,
  waiting,
  error;

  static OrderHistoryStatus fromOutbox(OutboxState? state) => switch (state) {
    OutboxState.done => synced,
    OutboxState.pending ||
    OutboxState.sending ||
    OutboxState.failedRetryable => waiting,
    OutboxState.failedPermanent || null => error,
  };
}

/// Chỉ lấy năm, tháng, ngày của hai mốc; đây là ngày lịch Việt Nam,
/// không phải thời điểm để gọi toUtc(). Hai đầu đều được tính trong khoảng.
typedef OrderHistoryOptions = ({
  DateTime? fromVn,
  DateTime? throughVn,
  OrderHistoryStatus? status,
});

const OrderHistoryOptions noOrderHistoryOptions = (
  fromVn: null,
  throughVn: null,
  status: null,
);

typedef OrderHistoryFilter = ({OrderHistoryOptions options, String code});

const OrderHistoryFilter noOrderHistoryFilter = (
  options: noOrderHistoryOptions,
  code: '',
);

/// Chỉ đọc DB trên máy, không gọi mạng. Trang phát lại khi dữ liệu đổi.
abstract interface class OrderHistoryDao {
  Stream<OrderHistoryPage> watchPage({
    required int limit,
    required int offset,
    OrderHistoryFilter filter = noOrderHistoryFilter,
  });
}
