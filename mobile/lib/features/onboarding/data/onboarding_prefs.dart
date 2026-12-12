import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Lưu trạng thái "đã qua màn chào mừng" vào Keystore / Keychain.
/// Khoá v1 để có thể thêm bước mới mà không ảnh hưởng user cũ.
abstract interface class OnboardingPrefs {
  Future<bool> isDone();
  Future<void> markDone();
}

final class SecureOnboardingPrefs implements OnboardingPrefs {
  const SecureOnboardingPrefs();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'onboarding_v1_done';

  @override
  Future<bool> isDone() async {
    final v = await _storage.read(key: _key);
    return v == 'true';
  }

  @override
  Future<void> markDone() => _storage.write(key: _key, value: 'true');
}

/// Inject vào WelcomeScreen và SplashScreen. Test dùng overrideWith.
final onboardingPrefsProvider = Provider<OnboardingPrefs>(
  (_) => const SecureOnboardingPrefs(),
  name: 'onboardingPrefs',
);
