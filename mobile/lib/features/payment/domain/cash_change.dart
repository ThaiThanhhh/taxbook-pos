/// F09 – tính tiền thối khi khách đưa tiền mặt. Dart thuần: không Flutter,
/// không DB, không mạng.
///
/// Tiền là `int` VND. `cashChange` ném lỗi khi đầu vào sai thay vì trả tổng 0.
library;

/// Lỗi đầu vào của [cashChange].
enum CashChangeError implements Exception {
  /// Số tiền phải thu (`dueVnd`) phải ≥ 1.
  dueNotPositive,

  /// Số tiền khách đưa (`tenderVnd`) không được âm.
  tenderNegative,
}

/// Kết quả tính tiền thối.
///
/// - Khi khách đưa đủ hoặc thừa: [canConfirm] = true, [changeVnd] = số thối,
///   [shortVnd] = 0.
/// - Khi khách đưa thiếu: [canConfirm] = false, [changeVnd] = 0,
///   [shortVnd] = số còn thiếu.
final class CashQuote {
  const CashQuote({
    required this.canConfirm,
    required this.shortVnd,
    required this.changeVnd,
  });

  /// Có thể xác nhận thu tiền không. False khi khách đưa thiếu.
  final bool canConfirm;

  /// Số tiền khách còn thiếu (VND). 0 khi đã đủ/thừa.
  final int shortVnd;

  /// Tiền thối lại (VND). 0 khi khách đưa thiếu.
  final int changeVnd;

  @override
  bool operator ==(Object other) =>
      other is CashQuote &&
      other.canConfirm == canConfirm &&
      other.shortVnd == shortVnd &&
      other.changeVnd == changeVnd;

  @override
  int get hashCode => Object.hash(canConfirm, shortVnd, changeVnd);

  @override
  String toString() =>
      'CashQuote(canConfirm: $canConfirm, shortVnd: $shortVnd, '
      'changeVnd: $changeVnd)';
}

/// Tính tiền thối cho thanh toán tiền mặt.
///
/// - [dueVnd] < 1 → ném [CashChangeError.dueNotPositive].
/// - [tenderVnd] < 0 → ném [CashChangeError.tenderNegative].
/// - [tenderVnd] < [dueVnd] → `CashQuote(canConfirm: false, shortVnd:
///   due − tender, changeVnd: 0)`.
/// - còn lại → `canConfirm: true, changeVnd: tender − due, shortVnd: 0`.
CashQuote cashChange({required int dueVnd, required int tenderVnd}) {
  if (dueVnd < 1) {
    throw CashChangeError.dueNotPositive;
  }
  if (tenderVnd < 0) {
    throw CashChangeError.tenderNegative;
  }
  if (tenderVnd < dueVnd) {
    return CashQuote(
      canConfirm: false,
      shortVnd: dueVnd - tenderVnd,
      changeVnd: 0,
    );
  }
  return CashQuote(
    canConfirm: true,
    shortVnd: 0,
    changeVnd: tenderVnd - dueVnd,
  );
}
