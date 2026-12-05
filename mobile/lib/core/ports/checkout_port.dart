/// Hợp đồng giữa features/sales và features/payment. Dart thuần: không
/// Flutter, không drift, không mạng.
///
/// [CheckoutRequest] đi từ sales → payment qua GoRouter extra.
/// [PaymentResult] đi ngược lại khi người bán xác nhận thu tiền.
library;

/// Thông tin sales gửi sang màn thanh toán.
///
/// Chỉ chứa số tổng và số dòng; không nhét CartLine để features không phụ
/// thuộc lẫn nhau.
final class CheckoutRequest {
  const CheckoutRequest({required this.totalVnd, required this.itemCount});

  /// Số tiền phải thu, đơn vị VND, luôn ≥ 1.
  final int totalVnd;

  /// Số lượng món (tổng SL các dòng), hiển thị trên màn thanh toán.
  final int itemCount;
}

/// Kết quả thu tiền mà màn thanh toán trả về cho sales.
final class PaymentResult {
  const PaymentResult({
    required this.method,
    required this.tenderVnd,
    required this.changeVnd,
    required this.paidAt,
  });

  /// `'cash'` hoặc `'bank_qr'` — khớp với [PaymentMethod.dbValue] trong
  /// `core/db/db_values.dart`.
  final String method;

  /// Số tiền khách đưa (VND). Với `bank_qr` bằng đúng [CheckoutRequest.totalVnd].
  final int tenderVnd;

  /// Tiền thối (VND). 0 với `bank_qr` hoặc khi khách đưa đúng.
  final int changeVnd;

  /// Thời điểm xác nhận thu tiền, UTC. Lấy từ Clock tiêm vào, không
  /// gọi DateTime.now() trực tiếp trong widget.
  final DateTime paidAt;
}
