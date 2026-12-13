import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Bản giả khi backend chưa xong (`ENABLE_FAKE_AUTH=true`, chỉ flavor dev).
/// Mã xác nhận giả luôn là [fakeOtp]. Dữ liệu nằm trong RAM.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository(this._nowUtc);

  static const String fakeOtp = '123456';
  static const String refreshPrefix = 'fake-refresh-';
  static const int maxAttempts = 5;
  static const Duration accessLifetime = Duration(hours: 1);
  static const Duration lockDuration = Duration(minutes: 5);

  final DateTime Function() _nowUtc;
  final Set<String> _registered = {};
  int _attemptsLeft = maxAttempts;
  DateTime? _lockedUntil;
  int _serial = 0;

  @override
  Future<OtpChallenge> requestOtp(String phone) async => const OtpChallenge(
    resendAfter: Duration(seconds: 60),
    expiresIn: Duration(seconds: 300),
  );

  @override
  Future<VerifyOtpResult> verifyOtp({
    required String phone,
    required String otp,
  }) async {
    _checkOtp(otp);
    final isNew = !_registered.contains(phone);
    _registered.add(phone);
    return VerifyOtpResult(
      isNewUser: isNew,
      session: _newSession(
        AuthUser(
          id: 'fake-${phone.hashCode.abs()}',
          phone: phone,
          fullName: '',
          householdSetupDone: false,
        ),
      ),
    );
  }

  @override
  Future<AuthSession> register({
    required String phone,
    required String otp,
    required String fullName,
  }) async {
    _checkOtp(otp);
    if (!_registered.add(phone)) throw const PhoneExists();
    return _newSession(
      AuthUser(
        id: 'fake-${phone.hashCode.abs()}',
        phone: phone,
        fullName: fullName,
        householdSetupDone: false,
      ),
    );
  }

  @override
  Future<AuthSession> refresh(AuthSession current) async {
    if (!current.refreshToken.startsWith(refreshPrefix)) {
      throw const SessionExpired();
    }
    return _newSession(current.user);
  }

  @override
  Future<void> logout(String refreshToken) async {}

  void _checkOtp(String otp) {
    final now = _nowUtc();
    final lock = _lockedUntil;
    if (lock != null) {
      if (now.isBefore(lock)) throw OtpLocked(retryAt: lock);
      _lockedUntil = null;
      _attemptsLeft = maxAttempts;
    }
    if (otp == fakeOtp) {
      _attemptsLeft = maxAttempts;
      return;
    }
    _attemptsLeft--;
    if (_attemptsLeft <= 0) {
      final until = now.add(lockDuration);
      _lockedUntil = until;
      throw OtpLocked(retryAt: until);
    }
    throw OtpInvalid(remaining: _attemptsLeft);
  }

  AuthSession _newSession(AuthUser user) {
    _serial++;
    return AuthSession(
      accessToken: 'fake-access-$_serial',
      refreshToken: '$refreshPrefix$_serial',
      expiresAt: _nowUtc().add(accessLifetime),
      user: user,
    );
  }
}
