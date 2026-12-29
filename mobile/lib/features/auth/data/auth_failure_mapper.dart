import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';

/// Đổi lỗi Dio thành [AuthFailure]. Không đọc `message` của máy chủ và không
/// đưa nội dung request/response vào kết quả (có thể chứa SĐT, mã, token).
AuthFailure mapDioError(DioException error, DateTime nowUtc) {
  switch (error.type) {
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
      return const Offline();
    case DioExceptionType.badResponse:
      break;
    case DioExceptionType.badCertificate:
    case DioExceptionType.cancel:
    case DioExceptionType.unknown:
      return const Unknown();
  }

  final body = _errorBody(error.response?.data);
  final code = body['code'];
  Duration seconds(String key) {
    final v = body[key];
    return Duration(seconds: v is int && v > 0 ? v : 0);
  }

  // Mã PIN_* nhận ra theo `code`, không phụ thuộc mã HTTP máy chủ chọn.
  switch (code) {
    case 'PIN_INVALID':
      return PinInvalid(
        attemptsLeft: switch (body['attemptsLeft']) {
          final int n when n >= 0 => n,
          _ => 0,
        },
      );
    case 'PIN_LOCKED':
      return PinLocked(retryAt: nowUtc.add(seconds('retryAfterSec')));
    case 'PIN_WEAK':
      return const PinWeak();
  }

  return switch (error.response?.statusCode) {
    400 when code == 'OTP_INVALID' => OtpInvalid(
      remaining: switch (body['attemptsLeft']) {
        final int n when n >= 0 => n,
        _ => 0,
      },
    ),
    401 => const SessionExpired(),
    404 when code == 'PHONE_NOT_FOUND' => const PhoneNotFound(),
    404 when code == 'NOT_FOUND' &&
        (error.requestOptions.path == '/auth/pin/reset/request' ||
            error.requestOptions.path == '/auth/pin/reset/confirm') =>
      const PinResetUnavailable(),
    503 => const AuthServiceUnavailable(),
    409 when code == 'PHONE_EXISTS' => const PhoneExists(),
    410 => const OtpExpired(),
    423 => OtpLocked(retryAt: nowUtc.add(seconds('retryAfterSec'))),
    429 => RateLimited(retryAfter: seconds('retryAfterSec')),
    _ => const Unknown(),
  };
}

/// Hỗ trợ cả khung `{error: {code, ...}}` (openapi) lẫn khung phẳng.
Map<String, Object?> _errorBody(Object? data) {
  if (data is! Map<String, dynamic>) return const {};
  final inner = data['error'];
  return {...data, if (inner is Map<String, dynamic>) ...inner};
}
