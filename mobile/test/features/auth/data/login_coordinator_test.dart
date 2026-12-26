import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/firebase_phone_auth_service.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/login_api.dart';
import 'package:dt13_pos/features/auth/data/login_coordinator.dart';
import 'package:dt13_pos/features/auth/data/memory_otp_guard_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/login/login_controller.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_controller.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/firebase_login_providers.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';
import '../../../support/login_harness.dart';
import 'support/firebase_auth_test_double.dart';

class _PhoneAuthFake implements PhoneOtpService {
  _PhoneAuthFake(this.firebaseAuth);

  final TestFirebaseAuth firebaseAuth;

  PhoneOtpStart next = const PhoneOtpCodeSent(
    verificationId: 'verification-1',
    resendToken: 42,
  );
  String? token = 'fake-firebase-proof';
  void Function()? onStart;
  int starts = 0;
  int codeVerifications = 0;
  int automaticVerifications = 0;
  int? lastResendToken;

  @override
  Future<PhoneOtpStart> start({required String phone, int? resendToken}) async {
    starts++;
    onStart?.call();
    lastResendToken = resendToken;
    return next;
  }

  @override
  Future<String> verifyCode({
    required String verificationId,
    required String smsCode,
  }) async {
    codeVerifications++;
    if (smsCode != '123456') {
      throw FirebaseAuthException(code: 'invalid-verification-code');
    }
    return token!;
  }

  @override
  Future<String> verifyAutomatic(PhoneOtpAutoVerified result) async {
    automaticVerifications++;
    return token!;
  }
}

class _Harness {
  _Harness() {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          events.add(options.path);
          if (options.path == '/auth/login') {
            loginCalls++;
            loginBody = Map<String, dynamic>.from(
              options.data as Map<Object?, Object?>,
            );
            if (rejectLogin) {
              handler.reject(_error(options, 401));
              return;
            }
            handler.resolve(_response(options, challenge()));
            return;
          }
          if (options.path == '/auth/otp/verify') {
            verifyCalls++;
            verifyBody = Map<String, dynamic>.from(
              options.data as Map<Object?, Object?>,
            );
            if (rejectVerify) {
              handler.reject(_error(options, rejectStatus));
              return;
            }
            if (holdVerify) {
              verifyCompleter ??= Completer<void>();
              verifyStarted.complete();
              unawaited(
                verifyCompleter!.future.then(
                  (_) => handler.resolve(_response(options, verified())),
                ),
              );
              return;
            }
            handler.resolve(_response(options, verified()));
            return;
          }
          handler.reject(_error(options, 404));
        },
      ),
    );
  }

  final dio = Dio(BaseOptions(baseUrl: 'https://taxbook.invalid'));
  final phoneAuth = _PhoneAuthFake(TestFirebaseAuth());
  final events = <String>[];
  DateTime now = DateTime.utc(2026, 12, 22, 1);
  Completer<void>? verifyCompleter;
  final verifyStarted = Completer<void>();
  String responsePhone = '0901234567';
  bool setupDone = true;
  int rejectStatus = 401;
  bool rejectLogin = false;
  bool rejectVerify = false;
  bool holdVerify = false;
  int loginCalls = 0;
  int verifyCalls = 0;
  Map<String, dynamic>? loginBody;
  Map<String, dynamic>? verifyBody;

  LoginCoordinator get coordinator => LoginCoordinator(
    api: LoginApi(dio),
    phoneAuth: phoneAuth,
    nowUtc: () => now,
  );

  Map<String, dynamic> challenge() => {
    'otp_required': true,
    'challenge_id': '00000000-0000-4000-8000-000000000001',
    'expires_at': now.add(const Duration(minutes: 5)).toIso8601String(),
    'expires_in': 300,
  };

  Map<String, dynamic> verified() => {
    'access_token': 'access-token',
    'refresh_token': 'refresh-token',
    'expires_in': 900,
    'household_id': 'household-1',
    'role': 'OWNER',
    'user': {
      'id': 'account-1',
      'phone': responsePhone,
      'full_name': 'Test User',
      'role': 'OWNER',
      'householdSetupDone': setupDone,
    },
  };

  Response<Map<String, dynamic>> _response(
    RequestOptions options,
    Map<String, dynamic> data,
  ) => Response(requestOptions: options, statusCode: 200, data: data);

  DioException _error(RequestOptions options, int status) => DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<String>(
      requestOptions: options,
      statusCode: status,
      data: '{}',
    ),
  );

  void dispose() => dio.close(force: true);
}

class _BrokenStore extends MemorySessionStore {
  @override
  Future<void> save(AuthSession session) async {
    await super.save(session);
    throw StateError('storage unavailable');
  }
}

void main() {
  test(
    'cooldown starts after delivery and expiry during resend invalidates attempt',
    () async {
      final h = _Harness();
      addTearDown(h.dispose);
      final coordinator = h.coordinator;
      h.phoneAuth.onStart = () =>
          h.now = h.now.add(const Duration(seconds: 10));
      final attempt = await coordinator.start(
        phone: '0901234567',
        pin: '246810',
      );
      expect(attempt.resendAvailableAt, h.now.add(const Duration(seconds: 30)));
      h.now = attempt.challenge.expiresAt.subtract(const Duration(seconds: 1));
      await expectLater(
        coordinator.resend(attempt),
        throwsA(isA<OtpExpired>()),
      );
      expect(coordinator.isActive(attempt), isFalse);
    },
  );

  group('Firebase login controllers', () {
    late _Harness h;
    late ProviderContainer c;
    late ProviderSubscription<OtpState> page;
    late MemorySessionStore store;
    late MemoryLocalPinStore pins;
    late CountingAuthRepository repo;
    const phone = '0901234567';

    Future<void> start({bool broken = false}) async {
      h = _Harness()..setupDone = false;
      addTearDown(h.dispose);
      pins = MemoryLocalPinStore();
      await pins.saveHash(phone, PinHasher.hash('987654'));
      store = broken ? _BrokenStore() : MemorySessionStore();
      repo = CountingAuthRepository(() => h.now);
      c = ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(FakeClock(h.now)),
          loginOnlineProvider.overrideWithValue(true),
          firebaseLoginEnabledProvider.overrideWithValue(true),
          loginCoordinatorProvider.overrideWithValue(h.coordinator),
          sessionStoreProvider.overrideWithValue(store),
          localPinStoreProvider.overrideWithValue(pins),
          otpGuardStoreProvider.overrideWithValue(MemoryOtpGuardStore()),
          authRepositoryProvider.overrideWithValue(repo),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          errorHapticProvider.overrideWithValue(() {}),
          hapticProvider.overrideWithValue(() {}),
        ],
      );
      addTearDown(c.dispose);
      await c.read(authControllerProvider.future);
      c.listen(loginControllerProvider, (_, _) {});
      final login = c.read(loginControllerProvider.notifier);
      phone.split('').forEach(login.addPhoneDigit);
      login.focusPin();
      '246810'.split('').forEach(login.addPinDigit);
      await Future.wait([login.submit(), login.submit()]);
      expect(h.loginCalls, 1);
      expect(c.read(loginControllerProvider).pin, isEmpty);
      page = c.listen(otpControllerProvider, (_, _) {});
    }

    Future<void> verify([String code = '123456']) async {
      final otp = c.read(otpControllerProvider.notifier)..setCode(code);
      await otp.submit();
    }

    test(
      'manual replaces stale PIN only after verification, does not force setup',
      () async {
        await start();
        expect(
          PinHasher.matches('987654', (await pins.readHash(phone))!),
          isTrue,
        );
        await verify();
        expect(store.current?.user.householdSetupDone, false);
        expect(c.read(authControllerProvider).value?.isSignedIn, true);
        expect(c.read(loginDraftProvider), isNull);
        expect(
          PinHasher.matches('246810', (await pins.readHash(phone))!),
          isTrue,
        );
        expect(repo.requests + repo.verifies, 0);
      },
    );

    test('one wrong code does not lock', () async {
      await start();
      await verify('000000');
      expect(c.read(otpControllerProvider).guard.used, 1);
      expect(c.read(otpControllerProvider).isLocked(h.now), isFalse);
      expect(h.verifyCalls, 0);
    });

    test(
      'resend rejects voice and automatically verifies new credential',
      () async {
        await start();
        h.now = h.now.add(const Duration(seconds: 30));
        (c.read(clockProvider) as FakeClock).now = h.now;
        h.phoneAuth.next = PhoneOtpAutoVerified(
          h.phoneAuth.firebaseAuth.automaticCredential,
        );
        final otp = c.read(otpControllerProvider.notifier);
        expect(await otp.resend(channel: OtpChannel.voice), false);
        final verified = Completer<void>();
        c.listen(otpControllerProvider, (_, next) {
          if (next.status is LoginVerified) verified.complete();
        });
        expect(await otp.resend(), true);
        await verified.future.timeout(const Duration(seconds: 5));
        expect(h.phoneAuth.automaticVerifications, 1);
        expect(store.saves, 1);
        expect(repo.requests + repo.verifies, 0);
      },
    );

    for (final reason in ['401', '503', 'phone', 'storage']) {
      test('restart after $reason without activation or retry', () async {
        await start(broken: reason == 'storage');
        h.rejectVerify = int.tryParse(reason) != null;
        h.rejectStatus = int.tryParse(reason) ?? 401;
        if (reason == 'phone') h.responsePhone = '0901234568';
        await verify();
        expect(c.read(otpControllerProvider).failure, isA<SessionExpired>());
        expect(c.read(loginDraftProvider), isNull);
        await verify();
        expect(await c.read(otpControllerProvider.notifier).resend(), false);
        expect(h.verifyCalls, 1);
        expect(store.current, isNull);
        expect(c.read(authControllerProvider).value?.isSignedIn, false);
      });
    }

    test(
      'leaving OTP while backend is pending clears draft and ignores success',
      () async {
        await start();
        h.holdVerify = true;
        final pending = verify();
        await h.verifyStarted.future.timeout(const Duration(seconds: 5));
        page.close();
        h.verifyCompleter!.complete();
        await pending;
        expect(store.saves, 0);
        expect(c.read(loginDraftProvider), isNull);
        expect(c.read(loginChallengeProvider), isNull);
        expect(c.read(authControllerProvider).value?.isSignedIn, false);
      },
    );

    test('cancel while backend response is pending', () async {
      await start();
      h.holdVerify = true;
      final pending = verify();
      await h.verifyStarted.future.timeout(const Duration(seconds: 5));
      c.read(otpControllerProvider.notifier).cancelLogin();
      h.verifyCompleter!.complete();
      await pending;
      expect(store.saves, 0);
      expect(c.read(loginDraftProvider), isNull);
      expect(c.read(authControllerProvider).value?.isSignedIn, false);
    });
  });
  test('checks backend PIN challenge before starting Firebase', () async {
    final h = _Harness()..rejectLogin = true;
    addTearDown(h.dispose);

    await expectLater(
      h.coordinator.start(phone: '0901234567', pin: '246810'),
      throwsA(isA<PinInvalid>()),
    );
    expect(h.phoneAuth.starts, 0);
    expect(h.events, ['/auth/login']);
  });

  test('manual OTP verifies Firebase then sends challenge and token', () async {
    final h = _Harness();
    addTearDown(h.dispose);
    final coordinator = h.coordinator;

    final attempt = await coordinator.start(
      phone: '0901234567',
      pin: '246810',
      deviceId: 'device-1',
    );
    final session = await coordinator.verify(
      attempt: attempt,
      smsCode: '123456',
    );

    expect(h.phoneAuth.codeVerifications, 1);
    expect(h.verifyBody?['challenge_id'], attempt.challenge.challengeId);
    expect(h.verifyBody?['firebase_id_token'], 'fake-firebase-proof');
    expect(session.user.id, 'account-1');
    expect(session.user.phone, '0901234567');
    expect(session.user.fullName, 'Test User');
    expect(session.user.householdSetupDone, isTrue);
    expect(h.loginBody?['pin'], '246810');
  });

  test('automatic Firebase verification is supported', () async {
    final h = _Harness();
    h.phoneAuth.next = PhoneOtpAutoVerified(
      h.phoneAuth.firebaseAuth.automaticCredential,
    );
    addTearDown(h.dispose);
    final coordinator = h.coordinator;

    final attempt = await coordinator.start(phone: '0901234567', pin: '246810');
    await coordinator.verify(attempt: attempt);

    expect(h.phoneAuth.automaticVerifications, 1);
    expect(h.phoneAuth.codeVerifications, 0);
  });

  test(
    'resend reuses the backend challenge and Firebase resend token',
    () async {
      final h = _Harness();
      addTearDown(h.dispose);
      final coordinator = h.coordinator;
      final attempt = await coordinator.start(
        phone: '0901234567',
        pin: '246810',
      );

      expect(() => coordinator.resend(attempt), throwsA(isA<RateLimited>()));
      h.now = h.now.add(const Duration(seconds: 31));
      final resent = await coordinator.resend(attempt);

      expect(resent.challenge.challengeId, attempt.challenge.challengeId);
      expect(h.phoneAuth.lastResendToken, 42);
      expect(h.loginCalls, 1);
    },
  );

  test('expires without calling Firebase or backend verification', () async {
    final h = _Harness();
    addTearDown(h.dispose);
    final coordinator = h.coordinator;
    final attempt = await coordinator.start(phone: '0901234567', pin: '246810');

    h.now = h.now.add(const Duration(minutes: 5));
    await expectLater(
      coordinator.verify(attempt: attempt, smsCode: '123456'),
      throwsA(isA<OtpExpired>()),
    );
    expect(h.phoneAuth.codeVerifications, 0);
    expect(h.verifyCalls, 0);
  });

  test(
    'blocks duplicate submission and does not retry rejected challenge',
    () async {
      final h = _Harness();
      h.holdVerify = true;
      addTearDown(h.dispose);
      final coordinator = h.coordinator;
      final attempt = await coordinator.start(
        phone: '0901234567',
        pin: '246810',
      );

      final first = coordinator.verify(attempt: attempt, smsCode: '123456');
      for (var i = 0; i < 10 && h.verifyCompleter == null; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await expectLater(
        coordinator.verify(attempt: attempt, smsCode: '123456'),
        throwsA(isA<StateError>()),
      );
      expect(h.verifyCompleter, isNotNull);
      h.verifyCompleter!.complete();
      h.holdVerify = false;
      await first;

      h.rejectVerify = true;
      final rejectedAttempt = await coordinator.start(
        phone: '0901234567',
        pin: '246810',
      );
      await expectLater(
        coordinator.verify(attempt: rejectedAttempt, smsCode: '123456'),
        throwsA(isA<SessionExpired>()),
      );
      await expectLater(
        coordinator.verify(attempt: rejectedAttempt, smsCode: '123456'),
        throwsA(isA<StateError>()),
      );
    },
  );
}
