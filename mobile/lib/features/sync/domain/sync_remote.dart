/// F11 – hợp đồng gửi một đơn lên server. Dart thuần: không Flutter, không
/// Dio, không drift.
///
/// - Phản hồi HTTP, kể cả 4xx/5xx hoặc body lỗi, trả về [SyncAck].
/// - Lỗi tầng truyền (hết giờ chờ, mất mạng) ném [SyncTransportException].
/// - Không log header, không log token.
library;

/// Phản hồi của server cho một lần gửi.
final class SyncAck {
  const SyncAck({
    required this.statusCode,
    this.retryable,
    this.orderId,
    this.errorCode,
  });

  const SyncAck.unparseable(this.statusCode)
    : errorCode = 'UNPARSEABLE',
      retryable = null,
      orderId = null;

  /// Mã của lỗi khi đọc phản hồi, ưu tiên hơn mã HTTP.
  final String? errorCode;

  /// Mã HTTP, ví dụ 200, 201, 422, 500.
  final int statusCode;

  /// Trường `retryable` trong Problem Details. Chỉ nhận boolean;
  /// bỏ qua với HTTP thành công.
  final bool? retryable;

  /// Id đơn phía server khi tạo được (hoặc đã có từ lần gửi trước), không thì null.
  final String? orderId;
}

/// Lỗi tầng truyền: không nhận được phản hồi HTTP nào.
enum SyncTransportFailure {
  timeout('timeout'),
  connection('network');

  const SyncTransportFailure(this.code);

  /// Mã lưu vào `outbox.last_error_code`.
  final String code;
}

/// Remote ném lỗi này khi hết giờ chờ hoặc mất kết nối.
final class SyncTransportException implements Exception {
  const SyncTransportException(this.failure);

  final SyncTransportFailure failure;

  @override
  String toString() => 'SyncTransportException(${failure.code})';
}

/// Cổng gửi đơn. [idempotencyKey] là key đã sinh lúc tạo đơn; gửi lại phải
/// dùng đúng key đó để server không tạo đơn hai lần.
abstract interface class SyncRemote {
  Future<SyncAck> send(String payload, String idempotencyKey);
}
