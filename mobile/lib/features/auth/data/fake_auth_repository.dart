import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Bản giả khi backend chưa xong (`ENABLE_FAKE_AUTH=true`, chỉ flavor dev).
/// Mã xác nhận giả luôn là [fakeOtp]. Dữ liệu nằm trong RAM.
///
/// Mã PIN giả: app chưa có màn đặt PIN lần đầu, nên số nào chưa đặt PIN thì
/// PIN hiện tại là [fakePin]. Sau khi "quên PIN" xong, PIN là số vừa đặt.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository(this._nowUtc);

  static const String fakeOtp = '123456';
  static const String fakePin = '246810';
  static const String refreshPrefix = 'fake-refresh-';
  static const int maxAttempts = OtpPolicy.maxAttempts;
  static const Duration accessLifetime = Duration(hours: 1);
  static const Duration lockDuration = OtpPolicy.lockDuration;

  final DateTime Function() _nowUtc;
  final Set<String> _registered = {};
  final Map<String, String> _pins = {};
  int _attemptsLeft = maxAttempts;
  DateTime? _lockedUntil;
  int _pinLeft = PinPolicy.maxAttempts;
  DateTime? _pinLockedUntil;
  String? _pendingNewPhone;

  /// Mọi refresh token có số thứ tự nhỏ hơn mốc này đã bị đăng xuất (do đổi
  /// SĐT từ thiết bị khác).
  int _revokedBelow = 0;
  int _serial = 0;

  /// Đặt sẵn số đã có tài khoản (cho dev/test).
  void seedRegistered(String phone) => _registered.add(phone);

  /// PIN hiện tại của [phone] (cho test kiểm tra kết quả).
  String pinOf(String phone) => _pins[phone] ?? fakePin;

  /// Số đang là SĐT đăng nhập hợp lệ (cho test).
  bool isRegistered(String phone) => _registered.contains(phone);

  /// Đặt PIN sẵn cho [phone] (cho test).
  void seedPin(String phone, String pin) => _pins[phone] = pin;

  @override
  Future<OtpChallenge> requestOtp(
    String phone, {
    OtpChannel channel = OtpChannel.sms,
    OtpPurpose purpose = OtpPurpose.login,
  }) async {
    // Đăng ký mà số đã có tài khoản: máy chủ từ chối ngay từ bước xin mã.
    if (purpose == OtpPurpose.register && _registered.contains(phone)) {
      throw const PhoneExists();
    }
    // Mã mới → máy chủ cấp lại đủ số lần thử (nhưng đang khóa thì vẫn khóa).
    final lock = _lockedUntil;
    if (lock != null && _nowUtc().isBefore(lock)) {
      throw OtpLocked(retryAt: lock);
    }
    _attemptsLeft = maxAttempts;
    return const OtpChallenge(
      resendAfter: Duration(seconds: 60),
      expiresIn: Duration(seconds: 300),
      attemptsLeft: maxAttempts,
    );
  }

  /// Xác nhận mã KHÔNG tạo tài khoản: số mới chỉ thật sự có tài khoản sau
  /// [register] (giống máy chủ thật).
  @override
  Future<VerifyOtpResult> verifyOtp({
    required String phone,
    required String otp,
  }) async {
    _checkOtp(otp);
    final isNew = !_registered.contains(phone);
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
    required String fullName,
    required DateTime acceptedTermsAt,
    required String verificationToken,
    String? taxCode,
  }) async {
    if (!verificationToken.startsWith('fake-access-')) {
      throw const SessionExpired();
    }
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
    final n = _serialOf(current.refreshToken);
    if (n == null || n < _revokedBelow) throw const SessionExpired();
    return _newSession(current.user);
  }

  @override
  Future<void> logout(String refreshToken) async {}

  @override
  Future<OtpChallenge> requestPinReset(String phone) async {
    if (!_registered.contains(phone)) throw const PhoneNotFound();
    return _freshChallenge();
  }

  /// Kiểm PIN mới TRƯỚC mã (như máy chủ kiểm dữ liệu gửi lên trước): PIN yếu
  /// thì mã chưa bị tiêu hao.
  @override
  Future<void> confirmPinReset({
    required String phone,
    required String otp,
    required String newPin,
  }) async {
    if (!_registered.contains(phone)) throw const PhoneNotFound();
    if (!PinPolicy.isFormat(newPin) || PinPolicy.isWeak(newPin)) {
      throw const PinWeak();
    }
    _checkOtp(otp);
    _pins[phone] = newPin;
    // Đặt lại PIN cũng mở khóa đếm lượt sai PIN.
    _pinLeft = PinPolicy.maxAttempts;
    _pinLockedUntil = null;
  }

  @override
  Future<OtpChallenge> requestPhoneChange(
    AuthSession current, {
    required String newPhone,
    required String currentPin,
  }) async {
    _requireLive(current);
    final now = _nowUtc();
    final lock = _pinLockedUntil;
    if (lock != null) {
      if (now.isBefore(lock)) throw PinLocked(retryAt: lock);
      _pinLockedUntil = null;
      _pinLeft = PinPolicy.maxAttempts;
    }
    if (currentPin != pinOf(current.user.phone)) {
      _pinLeft--;
      if (_pinLeft <= 0) {
        final until = now.add(PinPolicy.lockDuration);
        _pinLockedUntil = until;
        throw PinLocked(retryAt: until);
      }
      throw PinInvalid(attemptsLeft: _pinLeft);
    }
    _pinLeft = PinPolicy.maxAttempts;
    if (newPhone == current.user.phone || _registered.contains(newPhone)) {
      throw const PhoneExists();
    }
    _pendingNewPhone = newPhone;
    return _freshChallenge();
  }

  @override
  Future<AuthSession> confirmPhoneChange(
    AuthSession current, {
    required String newPhone,
    required String otp,
  }) async {
    _requireLive(current);
    if (_pendingNewPhone != newPhone) throw const OtpExpired();
    _checkOtp(otp);

    final old = current.user.phone;
    _registered
      ..remove(old)
      ..add(newPhone);
    _pins[newPhone] = pinOf(old);
    _pins.remove(old);
    _pendingNewPhone = null;
    // Mọi phiên đang có (thiết bị khác) chết; phiên mới của máy này sống.
    _revokedBelow = _serial + 1;
    return _newSession(
      AuthUser(
        id: current.user.id,
        phone: newPhone,
        fullName: current.user.fullName,
        householdSetupDone: current.user.householdSetupDone,
      ),
    );
  }

  OtpChallenge _freshChallenge() {
    // Mã mới → cấp lại đủ lượt thử (đang khóa thì vẫn khóa).
    final lock = _lockedUntil;
    if (lock != null && _nowUtc().isBefore(lock)) {
      throw OtpLocked(retryAt: lock);
    }
    _attemptsLeft = maxAttempts;
    return const OtpChallenge(
      resendAfter: Duration(seconds: 60),
      expiresIn: Duration(seconds: 300),
      attemptsLeft: maxAttempts,
    );
  }

  void _requireLive(AuthSession s) {
    final n = _serialOf(s.refreshToken);
    if (!s.accessToken.startsWith('fake-access-') ||
        n == null ||
        n < _revokedBelow) {
      throw const SessionExpired();
    }
  }

  int? _serialOf(String refreshToken) => refreshToken.startsWith(refreshPrefix)
      ? int.tryParse(refreshToken.substring(refreshPrefix.length))
      : null;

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
