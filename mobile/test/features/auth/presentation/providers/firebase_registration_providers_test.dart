import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/features/auth/data/registration_coordinator.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/firebase_registration_providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../data/support/firebase_auth_test_double.dart';

void main() {
  late TargetPlatform? previousPlatform;

  setUp(() {
    previousPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = previousPlatform;
  });

  AppEnv environment({Flavor flavor = Flavor.dev, bool fakeAuth = false}) {
    return AppEnv(
      flavor: flavor,
      apiBaseUrl: 'https://taxbook.invalid/api/v1',
      enableHttpLog: false,
      enableFakeAuth: fakeAuth,
    );
  }

  ProviderContainer createContainer({
    required AppEnv env,
    TestFirebaseAuth? firebaseAuth,
    Dio? dio,
  }) {
    final container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(env),
        registrationFirebaseAuthProvider.overrideWith((ref) {
          if (firebaseAuth == null) {
            throw StateError('Firebase must not be initialized');
          }

          return firebaseAuth;
        }),
        if (dio != null) authDioProvider.overrideWithValue(dio),
      ],
    );

    addTearDown(container.dispose);

    return container;
  }

  test('fake auth disables Firebase registration', () {
    final container = createContainer(env: environment(fakeAuth: true));

    expect(container.read(firebaseRegistrationEnabledProvider), isFalse);

    expect(container.read(registrationCoordinatorProvider), isNull);
  });

  test('non-Android platform disables Firebase registration', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final container = createContainer(env: environment());

    expect(container.read(firebaseRegistrationEnabledProvider), isFalse);

    expect(container.read(registrationCoordinatorProvider), isNull);
  });

  test('staging and production use no dev Firebase project', () {
    for (final flavor in [Flavor.staging, Flavor.prod]) {
      final container = createContainer(env: environment(flavor: flavor));

      expect(container.read(firebaseRegistrationEnabledProvider), isFalse);

      expect(container.read(registrationCoordinatorProvider), isNull);
    }
  });

  test('Android dev real auth creates one coordinator', () {
    final auth = TestFirebaseAuth();

    final dio = Dio(BaseOptions(baseUrl: 'https://taxbook.invalid'));

    addTearDown(() => dio.close(force: true));

    final container = createContainer(
      env: environment(),
      firebaseAuth: auth,
      dio: dio,
    );

    expect(container.read(firebaseRegistrationEnabledProvider), isTrue);

    final first = container.read(registrationCoordinatorProvider);
    final second = container.read(registrationCoordinatorProvider);

    expect(first, isA<RegistrationCoordinator>());
    expect(second, same(first));
    expect(auth.verifyCalls, 0);
  });
}
