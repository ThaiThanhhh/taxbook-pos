/// Quy tắc nhập mã. Dart thuần, dùng chung cho app và bản giả.
abstract final class OtpPolicy {
  /// Số lần nhập sai tối đa trước khi bị khóa tạm.
  static const int maxAttempts = 3;

  /// Thời gian khóa khi máy chủ không nói rõ.
  static const Duration lockDuration = Duration(minutes: 10);
}

/// Số lần nhập sai và mốc hết khóa (UTC) của MỘT số điện thoại. Lưu xuống
/// máy để kill app, đổi số rồi quay lại cũng không xóa được.
final class OtpGuard {
  const OtpGuard({this.used = 0, this.retryAt});

  static const OtpGuard empty = OtpGuard();

  final int used;
  final DateTime? retryAt;

  int get left =>
      (OtpPolicy.maxAttempts - used).clamp(0, OtpPolicy.maxAttempts);

  bool isLocked(DateTime nowUtc) {
    final until = retryAt;
    return until != null && nowUtc.isBefore(until);
  }

  bool get isEmpty => used == 0 && retryAt == null;

  OtpGuard copyWith({int? used, DateTime? retryAt, bool clearLock = false}) =>
      OtpGuard(
        used: used ?? this.used,
        retryAt: clearLock ? null : (retryAt ?? this.retryAt),
      );

  @override
  bool operator ==(Object other) =>
      other is OtpGuard && other.used == used && other.retryAt == retryAt;

  @override
  int get hashCode => Object.hash(used, retryAt);
}
