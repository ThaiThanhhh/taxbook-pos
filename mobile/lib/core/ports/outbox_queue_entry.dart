/// Một đơn trong hàng đợi gửi (F18 / M-91). Dart thuần.
///
/// [localSeq] = `outbox.id` tự tăng — thứ tự tạo trên máy, dùng để sắp xếp
/// và hiện số thứ tự trên màn trạng thái đồng bộ.
library;

import 'package:dt13_pos/core/db/db_values.dart';

final class OutboxQueueEntry {
  const OutboxQueueEntry({
    required this.localSeq,
    required this.orderId,
    required this.tempNumber,
    required this.totalVnd,
    required this.createdAtUtc,
    required this.state,
  });

  /// `outbox.id` — local_seq ASC khi xếp hàng.
  final int localSeq;

  /// `orders.id` để mở chi tiết đơn.
  final String orderId;

  final String tempNumber;
  final int totalVnd;
  final DateTime createdAtUtc;
  final OutboxState state;

  /// Chip "Chờ gửi" cho pending/sending; "Lỗi — thử lại" cho failed_*.
  bool get isError =>
      state == OutboxState.failedRetryable ||
      state == OutboxState.failedPermanent;

  @override
  bool operator ==(Object other) =>
      other is OutboxQueueEntry &&
      other.localSeq == localSeq &&
      other.orderId == orderId &&
      other.tempNumber == tempNumber &&
      other.totalVnd == totalVnd &&
      other.createdAtUtc == createdAtUtc &&
      other.state == state;

  @override
  int get hashCode => Object.hash(
    localSeq,
    orderId,
    tempNumber,
    totalVnd,
    createdAtUtc,
    state,
  );
}
