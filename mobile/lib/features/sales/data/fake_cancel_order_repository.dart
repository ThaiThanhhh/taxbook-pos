import 'package:dt13_pos/features/sales/domain/cancel_order.dart';

/// Bản giả khi backend hủy đơn chưa xong (`ENABLE_FAKE_SYNC` / flavor dev).
///
/// Mặc định trả 200 sau 300ms. Test gán [onCancel] để giả 404/409.
final class FakeCancelOrderRepository implements CancelOrderRepository {
  FakeCancelOrderRepository({
    this.delay = const Duration(milliseconds: 300),
    this.onCancel,
  });

  /// Trễ giả lập mạng. Test có thể đặt [Duration.zero].
  final Duration delay;

  /// Null → luôn thành công. Gán trong test để trả lỗi / ghi nhận lời gọi.
  Future<CancelOrderResult> Function({
    required String orderId,
    required CancelReason reason,
    String? note,
  })?
  onCancel;

  final List<({String orderId, CancelReason reason, String? note})> calls = [];

  @override
  Future<CancelOrderResult> cancel({
    required String orderId,
    required CancelReason reason,
    String? note,
  }) async {
    calls.add((orderId: orderId, reason: reason, note: note));
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final handler = onCancel;
    if (handler != null) {
      return handler(orderId: orderId, reason: reason, note: note);
    }
    return const CancelOrderResult.ok();
  }
}
