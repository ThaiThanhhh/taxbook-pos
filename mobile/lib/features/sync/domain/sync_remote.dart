/// F11 – hợp đồng gửi một đơn lên server. Dart thuần: không Flutter, không
/// Dio, không drift.
///
/// Bản cài đặt thật (Dio, POST đơn) chưa làm ở F11. Quy ước cho bản cài đặt:
/// - Mọi phản hồi HTTP, kể cả 4xx/5xx, trả về [SyncAck].
/// - Lỗi tầng truyền (hết giờ chờ, mất mạng) ném [SyncTransportException].
/// - Không log header, không log token.
///
/// ## Quy tắc phân loại `retryable`
///
/// Server có thể trả body theo RFC 9457 (Problem Details) với trường
/// `retryable: true/false`. Trường này là tùy chọn; adapter đặt `null` nếu
/// server không gửi hoặc body không parse được.
///
/// [classifyAck] trong `outbox_worker.dart` áp dụng thứ tự sau:
/// 1. 2xx → `done` (bỏ qua `retryable`).
/// 2. `retryable: false` → `failed_permanent` (server tuyên bố lỗi vĩnh viễn).
/// 3. 422 thiếu cờ (null) → `failed_permanent` (dữ liệu không hợp lệ; gửi
///    lại không ích gì).
/// 4. 400, 401, 403, 404, 409 thiếu cờ (null) → `failed_permanent` (nhóm
///    "lỗi phía client"; server không gửi cờ nên ta phòng thủ bằng cách
///    dừng thay vì gửi lại vô hạn).
/// 5. 408, 429 thiếu cờ (null) → `failed_retryable` (timeout phía server và
///    rate-limit đều có nghĩa "thử lại sau").
/// 6. `retryable: true`, hoặc 5xx thiếu cờ → `failed_retryable`.
library;

/// Phản hồi của server cho một lần gửi.
final class SyncAck {
  const SyncAck({required this.statusCode, this.retryable, this.orderId});

  /// Mã HTTP, ví dụ 200, 201, 422, 500.
  final int statusCode;

  /// Trường `retryable` trong Problem Details. `null` nếu server không gửi
  /// hoặc body không parse được. Với 2xx giá trị này bị bỏ qua.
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
