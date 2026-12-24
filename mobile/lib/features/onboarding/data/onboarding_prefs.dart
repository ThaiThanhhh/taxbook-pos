import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Lưu trạng thái "đã qua màn chào mừng" vào Keystore / Keychain.
/// Khoá v1 để có thể thêm bước mới mà không ảnh hưởng user cũ.
abstract interface class OnboardingPrefs {
  Future<bool> isDone();
  Future<void> markDone();

  /// Lưu / đọc thông tin hộ KD đã nhập ở M-11 → M-12.
  /// Trả null khi chưa từng lưu (khác với lưu rồi nhưng trống).
  Future<void> saveSetup(BusinessSetup setup);
  Future<BusinessSetup?> readSetup();
}

/// Bản RAM: dùng cho test và khi chưa đăng nhập.
final class MemoryOnboardingPrefs implements OnboardingPrefs {
  MemoryOnboardingPrefs({this.done = false, this.setup});

  bool done;
  BusinessSetup? setup;

  @override
  Future<bool> isDone() async => done;

  @override
  Future<void> markDone() async => done = true;

  @override
  Future<void> saveSetup(BusinessSetup s) async => setup = s;

  @override
  Future<BusinessSetup?> readSetup() async => setup;
}

final class SecureOnboardingPrefs implements OnboardingPrefs {
  const SecureOnboardingPrefs();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'onboarding_v1_done';
  static const String _setupKey = 'onboarding_v1_setup';

  @override
  Future<bool> isDone() async {
    final v = await _storage.read(key: _key);
    return v == 'true';
  }

  @override
  Future<void> markDone() => _storage.write(key: _key, value: 'true');

  @override
  Future<void> saveSetup(BusinessSetup setup) =>
      _storage.write(key: _setupKey, value: setup.encode());

  @override
  Future<BusinessSetup?> readSetup() async =>
      BusinessSetup.decode(await _storage.read(key: _setupKey));
}

/// Inject vào WelcomeScreen và SplashScreen. Test dùng overrideWith.
final onboardingPrefsProvider = Provider<OnboardingPrefs>(
  (_) => const SecureOnboardingPrefs(),
  name: 'onboardingPrefs',
);
