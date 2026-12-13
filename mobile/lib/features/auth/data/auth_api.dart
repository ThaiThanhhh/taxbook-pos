import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/dto/auth_dtos.dart';

/// Gọi `/auth/*` bằng một [Dio] trần (không gắn AuthInterceptor: refresh
/// không được tự gọi lại chính nó). Chỉ ném [DioException]; việc đổi sang
/// `AuthFailure` làm ở `AuthRepositoryImpl`.
class AuthApi {
  const AuthApi(this._dio);

  final Dio _dio;

  Future<OtpRequestResponseDto> requestOtp(String phone) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/otp/request',
      data: OtpRequestDto(phone: phone).toJson(),
    );
    return OtpRequestResponseDto.fromJson(_body(res));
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

  Future<RefreshResponseDto> refresh(String refreshToken) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/auth/refresh',
      data: RefreshRequestDto(refreshToken: refreshToken).toJson(),
    );
    return RefreshResponseDto.fromJson(_body(res));
  }

  /// 204, không có body.
  Future<void> logout(String refreshToken) async {
    await _dio.post<void>(
      '/auth/logout',
      data: RefreshRequestDto(refreshToken: refreshToken).toJson(),
    );
  }

  Map<String, dynamic> _body(Response<Map<String, dynamic>> res) =>
      res.data ?? (throw const FormatException('Phản hồi rỗng'));
}
