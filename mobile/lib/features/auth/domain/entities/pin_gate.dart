/// Trạng thái kiểm PIN thiết bị: số lần sai và mốc hết khóa.
/// Lưu xuống kho khóa để kill app cũng không xóa được.
final class PinGate {
  const PinGate({this.wrong = 0, this.lockedUntil});

  static const PinGate empty = PinGate();

  /// Số lần nhập sai lần này (reset về 0 khi nhập đúng hoặc hết khóa).
  final int wrong;

  /// Khóa thiết bị đến mốc này (UTC). `null` = chưa khóa.
  final DateTime? lockedUntil;

  /// Lần sai còn được nhập trước khi khóa.
  int get attemptsLeft =>
      (PinGatePolicy.maxWrong - wrong).clamp(0, PinGatePolicy.maxWrong);

  bool isLocked(DateTime nowUtc) {
    final until = lockedUntil;
    return until != null && nowUtc.isBefore(until);
  }

  PinGate copyWith({
    int? wrong,
    DateTime? lockedUntil,
    bool clearLock = false,
  }) => PinGate(
    wrong: wrong ?? this.wrong,
    lockedUntil: clearLock ? null : (lockedUntil ?? this.lockedUntil),
  );

  @override
  bool operator ==(Object other) =>
      other is PinGate &&
      other.wrong == wrong &&
      other.lockedUntil == lockedUntil;

  @override
  int get hashCode => Object.hash(wrong, lockedUntil);
}

/// Quy tắc PIN thiết bị: 5 lần sai thì khóa 15 phút.
abstract final class PinGatePolicy {
  static const int maxWrong = 5;
  static const Duration lockDuration = Duration(minutes: 15);
}
