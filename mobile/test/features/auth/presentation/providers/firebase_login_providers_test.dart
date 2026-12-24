import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/firebase_login_providers.dart';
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

  AppEnv environment({Flavor flavor = Flavor.dev, bool fakeAuth = false}) =>
      AppEnv(
        flavor: flavor,
        apiBaseUrl: 'https://taxbook.invalid/api/v1',
        enableHttpLog: false,
        enableFakeAuth: fakeAuth,
      );

  ProviderContainer createContainer({
    required AppEnv env,
    TestFirebaseAuth? firebaseAuth,
  }) {
    final dio = Dio(BaseOptions(baseUrl: 'https://taxbook.invalid'));
    addTearDown(() => dio.close(force: true));
    final container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(env),
        registrationFirebaseAuthProvider.overrideWith((ref) {
          if (firebaseAuth == null) {
            throw StateError('Firebase must not be initialized');
          }
          return firebaseAuth;
        }),
        authDioProvider.overrideWithValue(dio),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('enables login only on Android dev with real auth', () {
    final container = createContainer(
      env: environment(),
      firebaseAuth: TestFirebaseAuth(),
    );

    expect(container.read(firebaseLoginEnabledProvider), isTrue);
    expect(container.read(loginCoordinatorProvider), isNotNull);
    expect(
      container.read(firebasePhoneAuthServiceProvider),
      same(container.read(firebasePhoneAuthServiceProvider)),
    );
  });

  test('shares the Firebase phone service gate with registration', () {
    final auth = TestFirebaseAuth();
    final container = createContainer(env: environment(), firebaseAuth: auth);

    final loginService = container.read(firebasePhoneAuthServiceProvider);
    final registrationService = container.read(
      firebasePhoneAuthServiceProvider,
    );

    expect(loginService, same(registrationService));
    expect(container.read(registrationCoordinatorProvider), isNotNull);
  });

  test('disables login for fake auth, non-Android, staging and production', () {
    final cases = <void Function()>[
      () {
        final container = createContainer(env: environment(fakeAuth: true));
        expect(container.read(firebaseLoginEnabledProvider), isFalse);
        expect(container.read(loginCoordinatorProvider), isNull);
      },
      () {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        final container = createContainer(env: environment());
        expect(container.read(firebaseLoginEnabledProvider), isFalse);
        expect(container.read(loginCoordinatorProvider), isNull);
      },
      () {
        for (final flavor in [Flavor.staging, Flavor.prod]) {
          final container = createContainer(env: environment(flavor: flavor));
          expect(container.read(firebaseLoginEnabledProvider), isFalse);
          expect(container.read(loginCoordinatorProvider), isNull);
        }
      },
    ];

    for (final testCase in cases) {
      testCase();
    }
  });
}
