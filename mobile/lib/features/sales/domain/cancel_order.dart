/// F20 / M-36 — hủy đơn. Dart thuần.
library;

/// Lý do hủy trên dialog. [apiValue] gửi trong body `reason`.
enum CancelReason {
  mistake('Bấm nhầm', 'mistake'),
  customerRefused('Khách không lấy nữa', 'customer_refused'),
  wrongQty('Sai số lượng', 'wrong_qty'),
  other('Lý do khác', 'other');

  const CancelReason(this.label, this.apiValue);

  final String label;

  /// Chuỗi ổn định gửi API (không phụ thuộc locale UI).
  final String apiValue;

  /// Parse từ DB / API. Không nhận ra → null (đơn hủy từ bản cũ / server lạ).
  static CancelReason? tryFromApiValue(String? raw) => raw == null
      ? null
      : values.where((r) => r.apiValue == raw).firstOrNull;
}

/// Kết quả một lần gọi hủy đơn.
final class CancelOrderResult {
  const CancelOrderResult._({required this.success, this.errorCode});

  const CancelOrderResult.ok() : this._(success: true);

  const CancelOrderResult.fail(String code)
    : this._(success: false, errorCode: code);

  final bool success;

  /// Null khi thành công. Ví dụ `not_found`, `PERIOD_LOCKED`, `network`.
  final String? errorCode;

  static const String notFound = 'not_found';
  static const String periodLocked = 'PERIOD_LOCKED';
  static const String network = 'network';
  static const String notEligible = 'not_eligible';
  static const String invoiceConflict = 'invoice_conflict';
  static const String idempotencyConflict = 'idempotency_conflict';
  static const String conflict = 'conflict';
  static const String invalidReason = 'invalid_reason';
  static const String unconfirmed = 'unconfirmed';
  static const String inProgress = 'in_progress';
}

/// Hợp đồng hủy đơn qua máy chủ. UI không biết fake hay Dio.
abstract interface class CancelOrderRepository {
  /// POST /sales/{id}/cancel — body `{ reason, note? }`.
  Future<CancelOrderResult> cancel({
    required String orderId,
    required CancelReason reason,
    String? note,
  });
}
