/// Che dữ liệu nhạy cảm trước khi đưa vào log / Sentry / `toString`.
///
/// Quy tắc dự án: không bao giờ in SĐT, OTP, PIN, token ra console.
abstract final class PiiMask {
  /// `0901234567` → `090****567`. Chuỗi quá ngắn che hết thành `****`.
  static String phone(String phone) {
    final digits = phone.trim();
    if (digits.length < 7) return '****';
    final hidden = '*' * (digits.length - 6);
    return '${digits.substring(0, 3)}$hidden'
        '${digits.substring(digits.length - 3)}';
  }
}
