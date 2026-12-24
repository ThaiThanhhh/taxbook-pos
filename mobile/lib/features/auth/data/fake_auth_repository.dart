import 'package:dt13_pos/core/constants/demo_account.dart';
import 'package:dt13_pos/features/auth/data/fake_account_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Bản giả khi backend chưa xong (`ENABLE_FAKE_AUTH=true`, chỉ flavor dev).
/// Mã xác nhận giả luôn là [fakeOtp].
///
/// Danh sách tài khoản lưu qua [FakeAccountStore] nên tắt/mở lại app vẫn
/// nhớ số đã đăng ký (đăng nhập vào thẳng app thay vì bị đẩy sang đăng ký).
/// Test dùng [MemoryFakeAccountStore] để mỗi test độc lập.
///
/// Mã PIN giả: số chưa đặt PIN thì PIN hiện tại là [fakePin].
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository(this._nowUtc, {FakeAccountStore? store})
    : _store = store ?? MemoryFakeAccountStore() {
    _ready = _load();
  }

  static const String fakeOtp = '123456';
  static const String fakePin = '246810';

  /// Tài khoản demo có sẵn khi chạy dev (đã đăng ký, đã thiết lập hộ): nhập
  /// số này + OTP [fakeOtp] là vào thẳng trang chủ. Số khác đi qua đăng ký.
  static const String demoPhone = kDemoPhone;
  static const String refreshPrefix = 'fake-refresh-';
  static const int maxAttempts = OtpPolicy.maxAttempts;
  static const Duration accessLifetime = Duration(hours: 1);
  static const Duration lockDuration = OtpPolicy.lockDuration;

  final DateTime Function() _nowUtc;
  final FakeAccountStore _store;
  final Map<String, FakeAccount> _accounts = {};
  late final Future<void> _ready;

  int _attemptsLeft = maxAttempts;
  DateTime? _lockedUntil;
  int _pinLeft = PinPolicy.maxAttempts;
  DateTime? _pinLockedUntil;
  String? _pendingNewPhone;

  /// Mọi refresh token có số thứ tự nhỏ hơn mốc này đã bị đăng xuất (do đổi
  /// SĐT từ thiết bị khác).
  int _revokedBelow = 0;
  int _serial = 0;

  /// Nạp tài khoản đã lưu. Bản đã lưu thắng bản seed (PIN đã đổi được giữ).
  Future<void> _load() async {
    for (final a in await _store.load()) {
      final seeded = _accounts[a.phone];
      _accounts[a.phone] = FakeAccount(
        phone: a.phone,
        fullName: a.fullName,
        pin: a.pin,
        setupDone: a.setupDone || (seeded?.setupDone ?? false),
      );
    }
  }

  Future<void> _persist() => _store.save([for (final a in _accounts.values) a]);

  /// Đặt sẵn số đã có tài khoản (cho dev/test). [setupDone] = true: đăng nhập
  /// xong vào thẳng trang chủ; false: còn phải qua onboarding.
  void seedRegistered(String phone, {bool setupDone = false}) {
    _accounts[phone] = FakeAccount(
      phone: phone,
      fullName: _accounts[phone]?.fullName ?? '',
      pin: _accounts[phone]?.pin,
      setupDone: setupDone || (_accounts[phone]?.setupDone ?? false),
    );
  }

  /// PIN hiện tại của [phone] (cho test kiểm tra kết quả).
  String pinOf(String phone) => _accounts[phone]?.pin ?? fakePin;

  /// Số đang là SĐT đăng nhập hợp lệ (cho test).
  bool isRegistered(String phone) => _accounts.containsKey(phone);

  /// Đặt PIN sẵn cho [phone] (cho test).
  void seedPin(String phone, String pin) {
    final a = _accounts[phone] ?? FakeAccount(phone: phone);
    _accounts[phone] = FakeAccount(
      phone: phone,
      fullName: a.fullName,
      pin: pin,
      setupDone: a.setupDone,
    );
  }

  /// Ghi nhận đã thiết lập hộ: đăng nhập sau này vào thẳng trang chủ.
  void seedSetupDone(String phone) {
    final a = _accounts[phone];
    if (a == null || a.setupDone) return;
    _accounts[phone] = FakeAccount(
      phone: phone,
      fullName: a.fullName,
      pin: a.pin,
      setupDone: true,
    );
  }

  @override
  Future<OtpChallenge> requestOtp(
    String phone, {
    OtpChannel channel = OtpChannel.sms,
    OtpPurpose purpose = OtpPurpose.login,
  }) async {
    await _ready;
    // Đăng ký mà số đã có tài khoản: máy chủ từ chối ngay từ bước xin mã.
    if (purpose == OtpPurpose.register && _accounts.containsKey(phone)) {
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

  /// Số chưa đăng ký → [PhoneNotFound]. Sai PIN →
  /// [PinInvalid] (tài khoản chưa đặt PIN dùng [fakePin]).
  @override
  Future<void> checkLogin({required String phone, required String pin}) async {
    await _ready;
    final account = _accounts[phone];
    if (account == null) throw const PhoneNotFound();
    if (pinOf(phone) != pin) {
      throw const PinInvalid(attemptsLeft: 0);
    }
  }

  /// Xác nhận mã KHÔNG tạo tài khoản: số mới chỉ thật sự có tài khoản sau
  /// [register] (giống máy chủ thật).
  @override
  Future<VerifyOtpResult> verifyOtp({
    required String phone,
    required String otp,
  }) async {
    await _ready;
    _checkOtp(otp);
    final account = _accounts[phone];
    return VerifyOtpResult(
      isNewUser: account == null,
      session: _newSession(
        AuthUser(
          id: 'fake-$phone',
          phone: phone,
          fullName: account?.fullName ?? '',
          householdSetupDone: account?.setupDone ?? false,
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
    required String pin,
    String? taxCode,
  }) async {
    await _ready;
    if (!verificationToken.startsWith('fake-access-')) {
      throw const SessionExpired();
    }
    if (!PinPolicy.isFormat(pin) || PinPolicy.isWeak(pin)) {
      throw const PinWeak();
    }
    if (_accounts.containsKey(phone)) throw const PhoneExists();
    _accounts[phone] = FakeAccount(phone: phone, fullName: fullName, pin: pin);
    await _persist();
    return _newSession(
      AuthUser(
        id: 'fake-$phone',
        phone: phone,
        fullName: fullName,
        householdSetupDone: false,
      ),
    );
  }

  @override
  Future<AuthSession> refresh(AuthSession current) async {
    await _ready;
    final n = _serialOf(current.refreshToken);
    if (n == null || n < _revokedBelow) throw const SessionExpired();
    return _newSession(current.user);
  }

  @override
  Future<void> logout(String refreshToken) async {}

  @override
  Future<void> markHouseholdSetupDone(AuthSession current) async {
    await _ready;
    final phone = current.user.phone;
    final a = _accounts[phone];
    if (a == null) return;
    if (!a.setupDone) {
      seedSetupDone(phone);
      await _persist();
    }
  }

  /// Đổi PIN khi đang đăng nhập: kiểm PIN cũ, đặt PIN mới (kiểm yếu trước).
  @override
  Future<void> changePin(
    AuthSession current, {
    required String currentPin,
    required String newPin,
  }) async {
    await _ready;
    _requireLive(current);
    final phone = current.user.phone;
    if (!PinPolicy.isFormat(newPin) || PinPolicy.isWeak(newPin)) {
      throw const PinWeak();
    }
    _checkPin(currentPin, pinOf(phone));
    _pinsSet(phone, newPin);
    await _persist();
  }

  @override
  Future<OtpChallenge> requestPinReset(String phone) async {
    await _ready;
    if (!_accounts.containsKey(phone)) throw const PhoneNotFound();
    return _freshChallenge();
  }

  /// Kiểm PIN mới TRƯỚC mã (như máy chủ kiểm dữ liệu gửi lên trước): PIN yếu
  /// thì mã chưa bị tiêu hao.
  @override
  Future<AuthSession> confirmPinReset({
    required String phone,
    required String otp,
    required String newPin,
  }) async {
    await _ready;
    if (!_accounts.containsKey(phone)) throw const PhoneNotFound();
    if (!PinPolicy.isFormat(newPin) || PinPolicy.isWeak(newPin)) {
      throw const PinWeak();
    }
    _checkOtp(otp);
    _pinsSet(phone, newPin);
    await _persist();
    return _newSession(
      AuthUser(
        id: 'fake-user-$phone',
        phone: phone,
        fullName: _accounts[phone]!.fullName,
        householdSetupDone: _accounts[phone]!.setupDone,
      ),
    );
  }

  @override
  Future<OtpChallenge> requestPhoneChange(
    AuthSession current, {
    required String newPhone,
    required String currentPin,
  }) async {
    await _ready;
    _requireLive(current);
    _checkPin(currentPin, pinOf(current.user.phone));
    if (newPhone == current.user.phone || _accounts.containsKey(newPhone)) {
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
    await _ready;
    _requireLive(current);
    if (_pendingNewPhone != newPhone) throw const OtpExpired();
    _checkOtp(otp);

    final old = current.user.phone;
    final account = _accounts.remove(old);
    if (account != null) {
      _accounts[newPhone] = FakeAccount(
        phone: newPhone,
        fullName: account.fullName,
        pin: account.pin,
        setupDone: account.setupDone,
      );
    }
    _pendingNewPhone = null;
    // Mọi phiên đang có (thiết bị khác) chết; phiên mới của máy này sống.
    _revokedBelow = _serial + 1;
    await _persist();
    return _newSession(
      AuthUser(
        id: current.user.id,
        phone: newPhone,
        fullName: current.user.fullName,
        householdSetupDone: current.user.householdSetupDone,
      ),
    );
  }

  /// Đếm lượt sai PIN + khóa theo đúng luật đã thống nhất với backend.
  void _checkPin(String currentPin, String expected) {
    final now = _nowUtc();
    final lock = _pinLockedUntil;
    if (lock != null) {
      if (now.isBefore(lock)) throw PinLocked(retryAt: lock);
      _pinLockedUntil = null;
      _pinLeft = PinPolicy.maxAttempts;
    }
    if (currentPin != expected) {
      _pinLeft--;
      if (_pinLeft <= 0) {
        final until = now.add(PinPolicy.lockDuration);
        _pinLockedUntil = until;
        throw PinLocked(retryAt: until);
      }
      throw PinInvalid(attemptsLeft: _pinLeft);
    }
    _pinLeft = PinPolicy.maxAttempts;
  }

  void _pinsSet(String phone, String pin) {
    final a = _accounts[phone];
    _accounts[phone] = FakeAccount(
      phone: phone,
      fullName: a?.fullName ?? '',
      pin: pin,
      setupDone: a?.setupDone ?? false,
    );
    // Đổi/đặt lại PIN cũng mở khóa đếm lượt sai PIN.
    _pinLeft = PinPolicy.maxAttempts;
    _pinLockedUntil = null;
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
