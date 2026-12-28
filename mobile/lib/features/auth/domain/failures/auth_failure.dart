/// Lỗi đăng nhập mà UI được phép thấy. Data layer đổi mã lỗi máy chủ và lỗi
/// mạng thành các loại này; UI không bao giờ thấy `DioException`.
sealed class AuthFailure implements Exception {
  const AuthFailure();

  @override
  String toString() => runtimeType.toString();
}

/// Sai mã xác nhận; còn [remaining] lần thử.
final class OtpInvalid extends AuthFailure {
  const OtpInvalid({required this.remaining});

  final int remaining;
}

final class OtpExpired extends AuthFailure {
  const OtpExpired();
}

/// Nhập sai quá nhiều lần; được thử lại từ [retryAt] (UTC).
final class OtpLocked extends AuthFailure {
  const OtpLocked({required this.retryAt});

  final DateTime retryAt;
}

final class PhoneExists extends AuthFailure {
  const PhoneExists();
}

final class PhoneNotFound extends AuthFailure {
  const PhoneNotFound();
}

/// Xin mã quá nhanh; chờ [retryAfter] rồi thử lại.
final class RateLimited extends AuthFailure {
  const RateLimited({required this.retryAfter});

  final Duration retryAfter;
}

final class Offline extends AuthFailure {
  const Offline();
}

/// Máy chủ từ chối refresh token (401): phải đăng nhập lại.
/// Ngoài danh sách đề bài; cần để phân biệt "hết phiên" với "mất mạng".
final class SessionExpired extends AuthFailure {
  const SessionExpired();
}

final class AuthServiceUnavailable extends AuthFailure {
  const AuthServiceUnavailable();
}

final class PinResetUnavailable extends AuthFailure {
  const PinResetUnavailable();
}

final class Unknown extends AuthFailure {
  const Unknown();
}

final class RefreshServerFailure extends Unknown {
  const RefreshServerFailure();
}

final class RotationUncertain extends Unknown {
  const RotationUncertain();
}

final class SessionChanged extends Unknown {
  const SessionChanged();
}

final class SessionStorageFailure extends Unknown {
  const SessionStorageFailure();
}

/// Sai mã PIN hiện tại khi đổi số (`PIN_INVALID`); còn [attemptsLeft] lần.
final class PinInvalid extends AuthFailure {
  const PinInvalid({required this.attemptsLeft});

  final int attemptsLeft;
}

/// Sai PIN quá nhiều lần: khóa chức năng đổi số tới [retryAt] (UTC).
final class PinLocked extends AuthFailure {
  const PinLocked({required this.retryAt});

  final DateTime retryAt;
}

/// Máy chủ từ chối PIN mới vì quá dễ đoán (`PIN_WEAK`).
final class PinWeak extends AuthFailure {
  const PinWeak();
}
