import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/auth_api.dart';
import 'package:dt13_pos/features/auth/data/auth_failure_mapper.dart';
import 'package:dt13_pos/features/auth/data/dto/auth_dtos.dart';
import 'package:dt13_pos/features/auth/domain/entities/access_identity.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Bản thật, nói chuyện với máy chủ. Mọi lỗi ra ngoài là [AuthFailure].
final class AuthRepositoryImpl implements AuthRepository {
  const AuthRepositoryImpl(this._api, this._nowUtc);

  final AuthApi _api;
  final DateTime Function() _nowUtc;

  @override
  Future<OtpChallenge> requestOtp(
    String phone, {
    OtpChannel channel = OtpChannel.sms,
    OtpPurpose purpose = OtpPurpose.login,
  }) => _guard(() async {
    final r = await _api.requestOtp(
      phone,
      channel: channel.name,
      purpose: purpose == OtpPurpose.register ? 'register' : null,
    );
    return OtpChallenge(
      resendAfter: Duration(seconds: r.resendAfterSec),
      expiresIn: Duration(seconds: r.expiresInSec),
      attemptsLeft: r.attemptsLeft,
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

  /// POST /auth/register. Gửi số, họ tên, MST (nếu có) và thời điểm đồng ý
  /// điều khoản (UTC). Phản hồi cùng khung với xác nhận mã.
  @override
  Future<AuthSession> register({
    required String phone,
    required String fullName,
    required DateTime acceptedTermsAt,
    required String verificationToken,
    required String pin,
    String? taxCode,
  }) => _guard(() async {
    final r = await _api.register(
      RegisterRequestDto(
        phone: phone,
        fullName: fullName,
        pin: pin,
        taxCode: taxCode,
        acceptedTermsAt: acceptedTermsAt.toUtc().toIso8601String(),
      ),
      verificationToken: verificationToken,
    );
    return AuthSession(
      accessToken: r.accessToken,
      refreshToken: r.refreshToken,
      expiresAt: _nowUtc().add(Duration(seconds: r.expiresIn)),
      user: r.user.toDomain(),
    );
  });

  @override
  Future<AuthSession> refresh(AuthSession current) async {
    if (current.rotationPending) throw const RotationUncertain();
    final old = accessIdentity(current.accessToken);
    if (old == null ||
        old.role == null ||
        old.account != current.user.id ||
        (current.householdId != null && old.household != current.householdId) ||
        (current.role != null && old.role != current.role) ||
        (old.role == 'OWNER') != current.user.isOwner) {
      throw const SessionChanged();
    }
    try {
      final r = await _api.refresh(current.refreshToken);
      final next = accessIdentity(r.accessToken);
      if (next != old ||
          r.householdId != old.household ||
          r.role != old.role ||
          current.refreshToken == r.refreshToken ||
          current.accessToken == r.accessToken) {
        throw const SessionChanged();
      }
      return current.copyWith(
        householdId: r.householdId,
        role: r.role,
        accessToken: r.accessToken,
        refreshToken: r.refreshToken,
        expiresAt: _nowUtc().add(Duration(seconds: r.expiresIn)),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) throw const SessionExpired();
      if ((e.response?.statusCode ?? 0) >= 500) {
        throw const RefreshServerFailure();
      }
      if (e.type == DioExceptionType.connectionError) {
        throw const Offline();
      }
      throw const RotationUncertain();
    } on FormatException {
      throw const RotationUncertain();
    }
  }

  @override
  Future<void> logout(String refreshToken) =>
      _guard(() => _api.logout(refreshToken));

  /// Máy chủ thật tự biết hộ đã tạo (qua API hộ kinh doanh), nên không cần
  /// báo thêm ở đây.
  @override
  Future<void> markHouseholdSetupDone(AuthSession current) async {}

  @override
  Future<OtpChallenge> requestPinReset(String phone) => _guard(() async {
    return _challenge(await _api.requestPinReset(phone));
  });

  @override
  Future<AuthSession> confirmPinReset({
    required String phone,
    required String otp,
    required String newPin,
  }) => _guard(() async {
    final r = await _api.confirmPinReset(
      PinResetConfirmDto(phone: phone, otp: otp, newPin: newPin),
    );
    return AuthSession(
      accessToken: r.accessToken,
      refreshToken: r.refreshToken,
      expiresAt: _nowUtc().add(Duration(seconds: r.expiresIn)),
      user: r.user.toDomain(),
    );
  });

  @override
  Future<void> changePin(
    AuthSession current, {
    required String currentPin,
    required String newPin,
  }) => _guard(
    () => _api.changePin(
      PinChangeRequestDto(currentPin: currentPin, newPin: newPin),
      accessToken: current.accessToken,
    ),
  );

  @override
  Future<OtpChallenge> requestPhoneChange(
    AuthSession current, {
    required String newPhone,
    required String currentPin,
  }) => _guard(() async {
    final r = await _api.requestPhoneChange(
      PhoneChangeRequestDto(newPhone: newPhone, currentPin: currentPin),
      accessToken: current.accessToken,
    );
    return _challenge(r);
  });

  @override
  Future<AuthSession> confirmPhoneChange(
    AuthSession current, {
    required String newPhone,
    required String otp,
  }) => _guard(() async {
    final r = await _api.confirmPhoneChange(
      PhoneChangeConfirmDto(newPhone: newPhone, otp: otp),
      accessToken: current.accessToken,
    );
    return AuthSession(
      accessToken: r.accessToken,
      refreshToken: r.refreshToken,
      expiresAt: _nowUtc().add(Duration(seconds: r.expiresIn)),
      user: r.user.toDomain(),
    );
  });

  OtpChallenge _challenge(OtpRequestResponseDto r) => OtpChallenge(
    resendAfter: Duration(seconds: r.resendAfterSec),
    expiresIn: Duration(seconds: r.expiresInSec),
    attemptsLeft: r.attemptsLeft,
  );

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
