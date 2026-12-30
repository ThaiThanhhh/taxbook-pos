import 'dart:convert';

import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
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
  const SecureOnboardingPrefs([this.scope = ''])
    : active = null,
      storage = const FlutterSecureStorage();
  const SecureOnboardingPrefs.scoped(
    this.scope, {
    required this.active,
    this.storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  });
  final String scope;
  final bool Function()? active;
  final FlutterSecureStorage storage;
  static final _tails = <String, Future<void>>{};

  void _check() {
    if (active?.call() == false) throw StateError('Onboarding session changed');
  }

  Future<T> _locked<T>(Future<T> Function() work) async {
    if (scope.isEmpty) return work();
    final previous = _tails[scope] ?? Future<void>.value();
    final operation = previous.then((_) async {
      _check();
      await _recover();
      _check();
      final result = await work();
      _check();
      return result;
    });
    final tail = operation.then<void>((_) {}, onError: (Object _) {});
    _tails[scope] = tail;
    try {
      return await operation;
    } finally {
      _tails.removeWhere(
        (key, value) => key == scope && identical(value, tail),
      );
    }
  }

  String get _journal => '${scope}onboarding_undo';

  // A failed compensation leaves the undo record for the next store instance.
  Future<void> _recover() async {
    final raw = await storage.read(key: _journal);
    if (raw == null) return;
    if (jsonDecode(raw) case [
      final String key,
      final String? old,
    ] when key == _key || key == _setupKey) {
      if (old == null) {
        await storage.delete(key: key);
      } else {
        await storage.write(key: key, value: old);
      }
      if (await storage.read(key: key) != old) throw StateError('Undo failed');
      await storage.delete(key: _journal);
      return;
    }
    throw const FormatException('Invalid onboarding journal');
  }

  Future<void> _write(String key, String value) => _locked(() async {
    if (scope.isEmpty) return storage.write(key: key, value: value);
    final old = await storage.read(key: key);
    _check();
    if (old == value) return;
    final undo = jsonEncode([key, old]);
    await storage.write(key: _journal, value: undo);
    try {
      if (await storage.read(key: _journal) != undo) {
        throw StateError('Onboarding journal unavailable');
      }
      _check();
      await storage.write(key: key, value: value);
      if (await storage.read(key: key) != value) {
        throw StateError('Write failed');
      }
      _check();
      await storage.delete(key: _journal);
      if (active?.call() == false) {
        await storage.write(key: _journal, value: undo);
        _check();
      }
    } catch (_) {
      await _recover();
      rethrow;
    }
  });
  String get _key => '${scope}onboarding_v1_done';
  String get _setupKey => '${scope}onboarding_v1_setup';

  @override
  Future<bool> isDone() async {
    final v = await _locked(() => storage.read(key: _key));
    return v == 'true';
  }

  @override
  Future<void> markDone() => _write(_key, 'true');

  @override
  Future<void> saveSetup(BusinessSetup setup) => _write(
    _setupKey,
    scope.isEmpty
        ? setup.encode()
        : jsonEncode([
            setup.shopName,
            setup.address,
            setup.phone,
            setup.industry.code,
          ]),
  );

  @override
  Future<BusinessSetup?> readSetup() async {
    final raw = await _locked(() => storage.read(key: _setupKey));
    if (raw == null || scope.isEmpty) return BusinessSetup.decode(raw);
    try {
      if (jsonDecode(raw) case [
        final String name,
        final String? address,
        final String phone,
        final String code,
      ]) {
        for (final industry in Industry.values) {
          if (industry.code == code && name.trim().isNotEmpty) {
            return BusinessSetup(
              shopName: name,
              address: address,
              phone: phone,
              industry: industry,
            );
          }
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

/// Inject vào WelcomeScreen và SplashScreen. Test dùng overrideWith.
final onboardingScopeProvider = Provider<String?>((ref) {
  if (ref.watch(fakeAuthActiveProvider)) return '';
  final (account, household) = ref.watch(
    authControllerProvider.select(
      (a) => (a.value?.user?.id, a.value?.householdId),
    ),
  );
  if (account == null || household == null) return null;
  return 'household.${base64Url.encode(utf8.encode(jsonEncode([account, household])))}.';
});

final onboardingPrefsProvider = Provider<OnboardingPrefs>((ref) {
  final scope = ref.watch(onboardingScopeProvider);
  if (scope == '') return const SecureOnboardingPrefs();
  final identity = ref.watch(
    authControllerProvider.select((a) {
      final s = a.value;
      return (s?.user?.id, s?.householdId, s?.loginId);
    }),
  );
  if (scope == null || identity.$3 == null) return _TemporaryOnboardingPrefs();
  return SecureOnboardingPrefs.scoped(
    scope,
    active: () {
      if (!ref.mounted) return false;
      final s = ref.read(authControllerProvider).value;
      return (s?.user?.id, s?.householdId, s?.loginId) == identity;
    },
  );
}, name: 'onboardingPrefs');

final class _TemporaryOnboardingPrefs implements OnboardingPrefs {
  BusinessSetup? _setup;
  bool _done = false;

  @override
  Future<bool> isDone() async => _done;
  @override
  Future<void> markDone() async => _done = true;
  @override
  Future<BusinessSetup?> readSetup() async => _setup;
  @override
  Future<void> saveSetup(BusinessSetup setup) async => _setup = setup;
}
