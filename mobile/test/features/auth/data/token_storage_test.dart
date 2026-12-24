import 'package:dt13_pos/features/auth/data/token_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('ghi → đọc lại bằng instance mới → xóa', () async {
    const first = AuthTokenStorage();
    expect(await first.read(), isNull);

    final saved = session();
    await first.save(saved);

    const reopened = AuthTokenStorage();
    final back = await reopened.read();
    expect(back, isNotNull);
    expect(back!.accessToken, saved.accessToken);
    expect(back.refreshToken, saved.refreshToken);
    expect(back.expiresAt, saved.expiresAt);
    expect(back.expiresAt.isUtc, isTrue);
    expect(back.user, saved.user);
    expect(await reopened.readAccessToken(), saved.accessToken);

    await reopened.clear();
    expect(await first.read(), isNull);
    expect(await first.readAccessToken(), isNull);
  });

  test('token chỉ nằm trong 4 khóa của phiên, không rò sang khóa lạ', () async {
    const storage = AuthTokenStorage();
    await storage.save(session());

    const native = FlutterSecureStorage();
    final allKeys = (await native.readAll()).keys.toSet();
    const owned = {
      AuthTokenStorage.accessTokenKey,
      AuthTokenStorage.refreshTokenKey,
      AuthTokenStorage.expiresAtKey,
      AuthTokenStorage.userKey,
    };
    // Không có khóa nào nằm ngoài bốn khóa đã khai báo.
    expect(allKeys.difference(owned), isEmpty);
  });

  test('clear chỉ xóa 4 khóa của phiên, giữ khóa khác', () async {
    const native = FlutterSecureStorage();
    await native.write(key: 'bank-settings', value: 'keep');
    const storage = AuthTokenStorage(storage: native);
    await storage.save(session());

    await storage.clear();

    expect(await storage.read(), isNull);
    expect(await native.read(key: 'bank-settings'), 'keep');
  });

  test(
    'real Auth discards a saved fake session and only its credentials',
    () async {
      const native = FlutterSecureStorage();
      const demoStore = AuthTokenStorage(storage: native, allowFakeAuth: true);
      const realStore = AuthTokenStorage(storage: native);
      await native.write(key: 'bank-settings', value: 'keep');
      final fake = session().copyWith(
        accessToken: 'fake-access-test',
        refreshToken: 'fake-refresh-test',
      );
      await demoStore.save(fake);
      expect(await demoStore.readAccessToken(), fake.accessToken);
      expect(await realStore.readBearer(), isNull);
      expect(await demoStore.read(), isNull);
      expect(await native.read(key: 'bank-settings'), 'keep');
    },
  );

  test('thiếu một mảnh của phiên → coi như chưa đăng nhập', () async {
    const native = FlutterSecureStorage();
    const storage = AuthTokenStorage(storage: native);
    await storage.save(session());
    await native.delete(key: AuthTokenStorage.userKey);

    expect(await storage.read(), isNull);
  });

  test('cache user hỏng → null, không ném lỗi', () async {
    const native = FlutterSecureStorage();
    const storage = AuthTokenStorage(storage: native);
    await storage.save(session());
    await native.write(
      key: AuthTokenStorage.userKey,
      value: '{không phải json',
    );

    expect(await storage.read(), isNull);
  });

  test('toString của phiên/user không lộ token hay số điện thoại', () {
    final s = session();

    expect(s.toString(), isNot(contains('access-1')));
    expect(s.toString(), isNot(contains('refresh-1')));
    expect(s.toString(), isNot(contains('0901234567')));
    expect(s.toString(), contains('090****567'));
  });
}
