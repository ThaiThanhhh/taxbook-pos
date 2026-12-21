import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dt13_pos/core/constants/demo_account.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/db/current_account.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Auth giả cho test: trạng thái đặt tay, đổi được giữa các tài khoản.
class _StubAuth extends AuthController {
  _StubAuth(this._initial);

  final AuthState _initial;

  @override
  Future<AuthState> build() async => _initial;

  void signInAs(AuthUser user) => state = AsyncData(AuthState(user: user));

  void signOut() => state = const AsyncData(AuthState.signedOut());
}

AuthUser _user(String phone) => AuthUser(
  id: 'fake-$phone',
  phone: phone,
  fullName: '',
  householdSetupDone: true,
);

ProviderContainer _container() {
  final c = ProviderContainer(
    overrides: [
      authControllerProvider.overrideWith(
        () => _StubAuth(const AuthState.signedOut()),
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<_StubAuth> _auth(ProviderContainer c) async {
  await c.read(authControllerProvider.future);
  return c.read(authControllerProvider.notifier) as _StubAuth;
}

void main() {
  // Đổi tài khoản mở DB mới khi DB cũ còn đang đóng (khác file).
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('chưa đăng nhập → không có tài khoản, không phải demo', () async {
    final c = _container();
    await _auth(c);
    expect(c.read(currentAccountIdProvider), isNull);
    expect(c.read(isDemoAccountProvider), isFalse);
  });

  test('đăng nhập số demo → nhận ra tài khoản demo', () async {
    final c = _container();
    final auth = await _auth(c);
    auth.signInAs(_user(kDemoPhone));
    expect(c.read(currentAccountIdProvider), 'fake-$kDemoPhone');
    expect(c.read(isDemoAccountProvider), isTrue);
  });

  test('đăng nhập số khác → không phải demo (danh sách món trống)', () async {
    final c = _container();
    final auth = await _auth(c);
    auth.signInAs(_user('0912345678'));
    expect(c.read(isDemoAccountProvider), isFalse);
  });

  test('đổi tài khoản → dựng DB mới, tài khoản cũ không dùng chung', () async {
    final c = _container();
    final auth = await _auth(c);

    auth.signInAs(_user(kDemoPhone));
    final dbDemo = c.read(appDatabaseProvider);

    auth.signInAs(_user('0912345678'));
    final dbNew = c.read(appDatabaseProvider);

    expect(identical(dbDemo, dbNew), isFalse);
  });

  test(
    'cùng tài khoản, làm mới token → giữ nguyên DB (không dựng lại)',
    () async {
      final c = _container();
      final auth = await _auth(c);

      auth.signInAs(_user(kDemoPhone));
      final first = c.read(appDatabaseProvider);

      // Cùng id, chỉ đổi cờ thiết lập hộ: không phải đổi tài khoản.
      auth.signInAs(
        const AuthUser(
          id: 'fake-$kDemoPhone',
          phone: kDemoPhone,
          fullName: 'Đã đổi tên',
          householdSetupDone: true,
        ),
      );
      expect(identical(c.read(appDatabaseProvider), first), isTrue);
    },
  );

  test(
    'đăng xuất → quay về DB trong bộ nhớ, không giữ dữ liệu tài khoản',
    () async {
      final c = _container();
      final auth = await _auth(c);

      auth.signInAs(_user(kDemoPhone));
      final signedIn = c.read(appDatabaseProvider);

      auth.signOut();
      expect(identical(c.read(appDatabaseProvider), signedIn), isFalse);
      expect(c.read(currentAccountIdProvider), isNull);
    },
  );
}
