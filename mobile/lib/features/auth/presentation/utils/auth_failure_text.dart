import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';

/// `75s` → `01:15`. Số âm tính là 0.
String formatMmSs(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final m = (total ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// Câu báo lỗi tiếng Việt đơn giản, không có thuật ngữ kỹ thuật.
String authFailureText(AuthFailure failure, {required DateTime nowUtc}) =>
    switch (failure) {
      OtpInvalid(:final remaining) when remaining > 0 =>
        'Mã không đúng. Bạn còn $remaining lần thử.',
      OtpInvalid() => 'Mã không đúng. Bạn đã dùng hết số lần thử.',
      OtpExpired() => 'Mã đã hết hạn. Bấm Gửi mã mới',
      OtpLocked(:final retryAt) =>
        'Bạn nhập sai quá nhiều lần. Thử lại sau '
            '${formatMmSs(retryAt.difference(nowUtc))}',
      RateLimited(:final retryAfter) =>
        'Bạn thử lại sau ${formatMmSs(retryAfter)}',
      Offline() => 'Chưa có mạng. Bạn kiểm tra Wi-Fi hoặc 4G rồi thử lại.',
      PhoneExists() => 'Số này đã có tài khoản. Bạn nhận mã để đăng nhập nhé.',
      PhoneNotFound() => 'Số này chưa có tài khoản. Bạn bấm Đăng ký nhé.',
      AuthServiceUnavailable() =>
        'Dịch vụ xác thực đang tạm ngừng. Bạn thử lại sau nhé.',
      PinResetUnavailable() =>
        'Máy chủ chưa hỗ trợ đặt lại mã PIN. Bạn liên hệ hỗ trợ nhé.',
      SessionExpired() || Unknown() => 'Chưa làm được. Bạn bấm Thử lại nhé.',
      PinInvalid(:final attemptsLeft) when attemptsLeft > 0 =>
        'Mã PIN chưa đúng. Bạn còn $attemptsLeft lần thử.',
      PinInvalid() => 'Mã PIN chưa đúng.',
      PinLocked(:final retryAt) =>
        'Bạn nhập sai PIN quá nhiều lần. Thử lại sau '
            '${formatMmSs(retryAt.difference(nowUtc))}',
      PinWeak() => 'PIN quá dễ đoán. Bạn chọn dãy số khác nhé.',
    };
