import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/auth_api.dart';
import 'package:dt13_pos/features/auth/data/auth_failure_mapper.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Bản thật, nói chuyện với máy chủ. Mọi lỗi ra ngoài là [AuthFailure].
final class AuthRepositoryImpl implements AuthRepository {
  const AuthRepositoryImpl(this._api, this._nowUtc);

  final AuthApi _api;
  final DateTime Function() _nowUtc;

  @override
  Future<OtpChallenge> requestOtp(String phone) => _guard(() async {
    final r = await _api.requestOtp(phone);
    return OtpChallenge(
      resendAfter: Duration(seconds: r.resendAfterSec),
      expiresIn: Duration(seconds: r.expiresInSec),
    );
  });

  @override
  Future<VerifyOtpResult> verifyOtp({
    required String phone,
    required String otp,
  }) => _guard(() async {
    final r = await _api.verifyOtp(phone: phone, otp: otp);
    return VerifyOtpResult(
      isNewUser: r.isNewUser,
      session: AuthSession(
        accessToken: r.accessToken,
        refreshToken: r.refreshToken,
        expiresAt: _nowUtc().add(Duration(seconds: r.expiresIn)),
        user: r.user.toDomain(),
      ),
    );
  });

  /// Hợp đồng API chưa có endpoint đăng ký. Chưa bịa đường dẫn: trả
  /// [Unknown] cho tới khi backend chốt (bản giả đã hỗ trợ để làm UI).
  @override
  Future<AuthSession> register({
    required String phone,
    required String otp,
    required String fullName,
  }) => Future<AuthSession>.error(const Unknown());

  @override
  Future<AuthSession> refresh(AuthSession current) => _guard(() async {
    final r = await _api.refresh(current.refreshToken);
    return current.copyWith(
      accessToken: r.accessToken,
      refreshToken: r.refreshToken,
      expiresAt: _nowUtc().add(Duration(seconds: r.expiresIn)),
    );
  });

  @override
  Future<void> logout(String refreshToken) =>
      _guard(() => _api.logout(refreshToken));

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on DioException catch (e) {
      throw mapDioError(e, _nowUtc());
    } on FormatException {
      throw const Unknown();
    } on TypeError {
      throw const Unknown();
    }
  }
}
