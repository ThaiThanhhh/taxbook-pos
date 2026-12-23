import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/auth/data/token_storage.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  AuthSession session(String accessToken) => AuthSession(
    accessToken: accessToken,
    refreshToken: 'refresh-$accessToken',
    expiresAt: DateTime.utc(2030),
    user: const AuthUser(
      id: 'user-1',
      phone: '+84901234567',
      fullName: 'Test User',
      householdSetupDone: true,
    ),
  );

  test('f04_provider_uses_secure_storage', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(tokenStorageProvider), isA<AuthTokenStorage>());
  });

  test('f04_storage_roundtrip_across_instances', () async {
    const first = AuthTokenStorage();
    expect(await first.readAccessToken(), isNull);
    await first.save(session('dev-token'));

    const recreated = AuthTokenStorage();
    expect(await recreated.readAccessToken(), 'dev-token');
    await recreated.clear();
    expect(await first.readAccessToken(), isNull);
  });

  test('f04_storage_clear_only_access_token', () async {
    const native = FlutterSecureStorage();
    await native.write(key: 'unrelated-key', value: 'keep');
    const storage = AuthTokenStorage(storage: native);
    await storage.save(session('dev-token'));
    expect(
      await native.read(key: AuthTokenStorage.userKey),
      contains('dev-token'),
    );

    await storage.clear();
    expect(await storage.readAccessToken(), isNull);
    expect(await native.read(key: 'unrelated-key'), 'keep');
  });

  test('f04_access_token_cannot_replace_only_part_of_session', () async {
    const storage = AuthTokenStorage();
    await storage.save(session('dev-token'));

    // Network token refresh must use the atomic session replacement path.
    await expectLater(
      storage.saveAccessToken('new-access-token'),
      throwsA(isA<SessionStorageFailure>()),
    );
    expect((await storage.read())?.refreshToken, 'refresh-dev-token');
  });
}
