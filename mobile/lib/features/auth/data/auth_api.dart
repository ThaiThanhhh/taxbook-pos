import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/dto/auth_dtos.dart';
import 'package:dt13_pos/features/auth/data/dto/refresh_contract.dart';

/// Gọi `/auth/*` bằng một [Dio] trần (không gắn AuthInterceptor: refresh
/// không được tự gọi lại chính nó). Việc đổi lỗi HTTP và lỗi định dạng sang
/// `AuthFailure` làm ở `AuthRepositoryImpl`.
class AuthApi {
  const AuthApi(this._dio);

  final Dio _dio;

  Future<OtpRequestResponseDto> requestOtp(
    String phone, {
    String channel = 'sms',
    String? purpose,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/otp/request',
      data: OtpRequestDto(
        phone: phone,
        channel: channel,
        purpose: purpose,
      ).toJson(),
    );
    return OtpRequestResponseDto.fromJson(_body(res));
  }

  /// Đăng ký. Bearer là token của lần xác nhận mã vừa xong (Dio này trần,
  /// không có interceptor tự gắn token).
  Future<VerifyOtpResponseDto> register(
    RegisterRequestDto body, {
    required String verificationToken,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/register',
      data: body.toJson(),
      options: Options(headers: {'Authorization': 'Bearer $verificationToken'}),
    );
    return VerifyOtpResponseDto.fromJson(_body(res));
  }

  Future<VerifyOtpResponseDto> verifyOtp({
    required String phone,
    required String otp,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/otp/verify',
      data: VerifyOtpRequestDto(phone: phone, otp: otp).toJson(),
    );
    return VerifyOtpResponseDto.fromJson(_body(res));
  }

  Future<RotatedTokens> refresh(String refreshToken) async {
    final res = await _dio.post<Object?>(
      '/auth/refresh',
      data: {'refresh_token': refreshToken},
      options: Options(followRedirects: false),
    );
    if (res.statusCode != 200) throw const FormatException();
    return RotatedTokens.fromJson(res.data);
  }

  /// 204, không có body.
  Future<void> logout(String refreshToken) async {
    await _dio.post<void>(
      '/auth/logout',
      data: {'refresh_token': refreshToken},
    );
  }

  /// POST /auth/pin/reset/request. Không cần đăng nhập.
  Future<OtpRequestResponseDto> requestPinReset(String phone) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/pin/reset/request',
      data: PinResetRequestDto(phone: phone).toJson(),
    );
    return OtpRequestResponseDto.fromJson(_body(res));
  }

  /// POST /auth/pin/reset/confirm. Trả phiên mới cho thiết bị này.
  Future<VerifyOtpResponseDto> confirmPinReset(PinResetConfirmDto body) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/pin/reset/confirm',
      data: body.toJson(),
    );
    return VerifyOtpResponseDto.fromJson(_body(res));
  }

  /// POST /auth/phone/change/request. Bearer là token phiên hiện tại.
  /// POST /auth/pin/change. Đổi PIN khi đang đăng nhập (kiểm PIN cũ).
  Future<void> changePin(
    PinChangeRequestDto body, {
    required String accessToken,
  }) async {
    await _dio.post<void>(
      '/auth/pin/change',
      data: body.toJson(),
      options: _bearer(accessToken),
    );
  }

  Future<OtpRequestResponseDto> requestPhoneChange(
    PhoneChangeRequestDto body, {
    required String accessToken,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/phone/change/request',
      data: body.toJson(),
      options: _bearer(accessToken),
    );
    return OtpRequestResponseDto.fromJson(_body(res));
  }

  /// POST /auth/phone/change/confirm. Trả phiên mới cho thiết bị này.
  Future<VerifyOtpResponseDto> confirmPhoneChange(
    PhoneChangeConfirmDto body, {
    required String accessToken,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/phone/change/confirm',
      data: body.toJson(),
      options: _bearer(accessToken),
    );
    return VerifyOtpResponseDto.fromJson(_body(res));
  }

  Options _bearer(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});

  Map<String, dynamic> _body(Response<Map<String, dynamic>> res) =>
      res.data ?? (throw const FormatException('Phản hồi rỗng'));
}
