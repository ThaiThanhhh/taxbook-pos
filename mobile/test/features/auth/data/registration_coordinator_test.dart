import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/firebase_phone_auth_service.dart';
import 'package:dt13_pos/features/auth/data/registration_api.dart';
import 'package:dt13_pos/features/auth/data/registration_coordinator.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/firebase_auth_test_double.dart';

class _Harness {
  _Harness() {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final path = options.path;

          if (path == '/auth/register/start') {
            auth.events.add('backend:start');

            startRequests.add(
              Map<String, dynamic>.from(options.data as Map<String, dynamic>),
            );

            if (failStart) {
              handler.reject(_httpError(options, 429));
              return;
            }

            final suffix = startRequests.length.toString().padLeft(12, '0');

            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'otp_required': true,
                  'challenge_id': '00000000-0000-4000-8000-$suffix',
                  'expires_at': DateTime.now()
                      .toUtc()
                      .add(Duration(seconds: expiresIn))
                      .toIso8601String(),
                  'expires_in': expiresIn,
                  'resend_after_seconds': 30,
                },
              ),
            );
            return;
          }

          if (path == '/auth/register') {
            auth.events.add('backend:register');

            registerRequests.add(
              Map<String, dynamic>.from(options.data as Map<String, dynamic>),
            );

            if (failRegister) {
              handler.reject(_httpError(options, 409));
              return;
            }

            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 201,
                data: {
                  'access_token': 'test-access-token',
                  'refresh_token': 'test-refresh-token',
                  'expires_in': 900,
                  'account_id': '10000000-0000-4000-8000-000000000001',
                  'household_id': '20000000-0000-4000-8000-000000000001',
                  'role': 'OWNER',
                  'onboarding_required': true,
                },
              ),
            );
            return;
          }

          handler.reject(_httpError(options, 404));
        },
      ),
    );

    coordinator = RegistrationCoordinator(
      api: RegistrationApi(dio),
      phoneAuth: FirebasePhoneAuthService(auth),
    );
  }

  final auth = TestFirebaseAuth();

  final dio = Dio(BaseOptions(baseUrl: 'https://taxbook.invalid'));

  final startRequests = <Map<String, dynamic>>[];
  final registerRequests = <Map<String, dynamic>>[];

  late final RegistrationCoordinator coordinator;

  bool failStart = false;
  bool failRegister = false;
  int expiresIn = 300;

  final acceptedAt = DateTime.utc(2026, 1, 1);

  DioException _httpError(RequestOptions options, int status) {
    return DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response<Map<String, dynamic>>(
        requestOptions: options,
        statusCode: status,
        data: {'message': 'Test backend failure'},
      ),
    );
  }

  Future<RegistrationAttempt> start() {
    return coordinator.start(phone: '0901234567', deviceId: 'test-device');
  }

  Future<RegistrationSessionResponse> complete(
    RegistrationAttempt attempt, {
    String? smsCode = '123456',
    String pin = '246810',
  }) {
    return coordinator.complete(
      attempt: attempt,
      fullName: 'Test User',
      pin: pin,
      acceptedTermsAt: acceptedAt,
      smsCode: smsCode,
      taxCode: '0123456789',
    );
  }

  void dispose() {
    dio.close(force: true);
  }
}

void main() {
  late _Harness h;

  setUp(() {
    h = _Harness();
  });

  tearDown(() {
    h.dispose();
  });

  test('backend challenge is created before Firebase OTP', () async {
    final attempt = await h.start();

    expect(h.auth.events, ['backend:start', 'firebase:start']);

    expect(h.startRequests.single['phone'], '0901234567');
    expect(h.startRequests.single['device_id'], 'test-device');
    expect(attempt.otp, isA<PhoneOtpCodeSent>());
    expect(attempt.isExpired, isFalse);
    expect(h.registerRequests, isEmpty);
  });

  test('manual OTP sends correct registration payload', () async {
    final attempt = await h.start();
    final session = await h.complete(attempt);

    expect(h.auth.events, [
      'backend:start',
      'firebase:start',
      'firebase:signin',
      'firebase:signout',
      'backend:register',
    ]);

    expect(h.registerRequests.single, {
      'phone': '0901234567',
      'full_name': 'Test User',
      'pin': '246810',
      'accepted_terms_at': h.acceptedAt.toIso8601String(),
      'tax_code': '0123456789',
      'challenge_id': attempt.challenge.challengeId,
      'firebase_id_token': 'test-firebase-id-token',
    });

    expect(session.accessToken, 'test-access-token');
    expect(session.refreshToken, 'test-refresh-token');
  });

  test('automatic verification does not require manual OTP', () async {
    h.auth.mode = TestStartMode.automatic;

    final attempt = await h.start();

    expect(attempt.otp, isA<PhoneOtpAutoVerified>());

    await h.complete(attempt, smsCode: null);

    expect(h.registerRequests, hasLength(1));
    expect(h.auth.signInCalls, 1);
  });

  test('backend start failure prevents Firebase request', () async {
    h.failStart = true;

    await expectLater(h.start(), throwsA(isA<DioException>()));

    expect(h.auth.verifyCalls, 0);
    expect(h.registerRequests, isEmpty);
  });

  test('invalid phone does not reach backend', () async {
    await expectLater(
      h.coordinator.start(phone: 'invalid'),
      throwsFormatException,
    );

    expect(h.startRequests, isEmpty);
    expect(h.auth.verifyCalls, 0);
  });

  test('Firebase failure prevents backend registration', () async {
    final attempt = await h.start();

    h.auth.signInError = FirebaseAuthException(
      code: 'invalid-verification-code',
    );

    await expectLater(
      h.complete(attempt),
      throwsA(isA<FirebaseAuthException>()),
    );

    expect(h.registerRequests, isEmpty);

    h.auth.signInError = null;

    await h.complete(attempt);

    expect(h.registerRequests, hasLength(1));
  });

  test('resend replaces the old registration challenge', () async {
    final first = await h.start();
    final second = await h.coordinator.resend(first);

    expect(first.challenge.challengeId, isNot(second.challenge.challengeId));

    expect(h.auth.receivedResendToken, 42);
    expect(h.startRequests, hasLength(2));

    await expectLater(h.complete(first), throwsStateError);

    await h.complete(second);

    expect(
      h.registerRequests.single['challenge_id'],
      second.challenge.challengeId,
    );
  });

  test('concurrent start operations are rejected', () async {
    final first = h.start();

    await expectLater(h.start(), throwsStateError);

    await first;

    expect(h.startRequests, hasLength(1));
  });

  test('completed challenge cannot be reused', () async {
    final attempt = await h.start();

    await h.complete(attempt);

    await expectLater(h.complete(attempt), throwsStateError);

    expect(h.registerRequests, hasLength(1));
  });

  test('discard invalidates active registration attempt', () async {
    final attempt = await h.start();

    h.coordinator.discard();

    await expectLater(h.complete(attempt), throwsStateError);

    expect(h.registerRequests, isEmpty);
  });

  test('expired challenge prevents Firebase request', () async {
    h.expiresIn = 1;

    await expectLater(h.start(), throwsStateError);

    expect(h.auth.verifyCalls, 0);
  });

  test('failed registration cannot reuse exchanged token', () async {
    final attempt = await h.start();

    h.failRegister = true;

    await expectLater(h.complete(attempt), throwsA(isA<DioException>()));

    h.failRegister = false;

    await expectLater(h.complete(attempt), throwsStateError);

    expect(h.registerRequests, hasLength(1));
  });

  test('invalid PIN and missing OTP prevent sign-in', () async {
    final attempt = await h.start();

    await expectLater(h.complete(attempt, pin: '123'), throwsFormatException);

    await expectLater(
      h.complete(attempt, smsCode: null),
      throwsFormatException,
    );

    expect(h.auth.signInCalls, 0);
    expect(h.registerRequests, isEmpty);
  });

  test('concurrent completion operations are rejected', () async {
    final attempt = await h.start();

    final first = h.complete(attempt);

    await expectLater(h.complete(attempt), throwsStateError);

    await first;

    expect(h.registerRequests, hasLength(1));
  });

  group('two-stage registration', () {
    Future<RegistrationSessionResponse> finish(
      VerifiedRegistrationAttempt verified,
    ) {
      return h.coordinator.completeVerified(
        verified: verified,
        fullName: 'Test User',
        pin: '246810',
        acceptedTermsAt: h.acceptedAt,
      );
    }

    test('verifies OTP without creating account', () async {
      final attempt = await h.start();

      final verified = await h.coordinator.verifyOtp(
        attempt: attempt,
        smsCode: '123456',
      );

      expect(verified.phone, '0901234567');
      expect(h.registerRequests, isEmpty);
      expect(h.auth.signInCalls, 1);
      expect(h.auth.signOutCalls, 1);

      final session = await finish(verified);

      expect(session.accessToken, 'test-access-token');
      expect(h.registerRequests, hasLength(1));
      expect(h.auth.signInCalls, 1);

      await expectLater(finish(verified), throwsStateError);

      expect(h.registerRequests, hasLength(1));
    });

    test('supports automatic OTP in two-stage flow', () async {
      h.auth.mode = TestStartMode.automatic;

      final attempt = await h.start();

      final verified = await h.coordinator.verifyOtp(attempt: attempt);

      expect(h.registerRequests, isEmpty);

      await finish(verified);

      expect(h.auth.signInCalls, 1);
      expect(h.registerRequests, hasLength(1));
    });

    test('discard invalidates verified attempt', () async {
      final attempt = await h.start();

      final verified = await h.coordinator.verifyOtp(
        attempt: attempt,
        smsCode: '123456',
      );

      h.coordinator.discard();

      await expectLater(finish(verified), throwsStateError);

      expect(h.registerRequests, isEmpty);
    });

    test('new challenge invalidates previous verification', () async {
      final first = await h.start();

      final verified = await h.coordinator.verifyOtp(
        attempt: first,
        smsCode: '123456',
      );

      final second = await h.start();

      await expectLater(finish(verified), throwsStateError);

      final newVerified = await h.coordinator.verifyOtp(
        attempt: second,
        smsCode: '123456',
      );

      await finish(newVerified);

      expect(
        h.registerRequests.single['challenge_id'],
        second.challenge.challengeId,
      );
    });

    test('expired verified challenge prevents registration', () async {
      h.expiresIn = 4;

      final attempt = await h.start();

      final verified = await h.coordinator.verifyOtp(
        attempt: attempt,
        smsCode: '123456',
      );

      await Future<void>.delayed(const Duration(seconds: 4));

      expect(verified.isExpired, isTrue);

      await expectLater(finish(verified), throwsStateError);

      expect(h.registerRequests, isEmpty);
    });

    test('backend failure consumes verified attempt', () async {
      final attempt = await h.start();

      final verified = await h.coordinator.verifyOtp(
        attempt: attempt,
        smsCode: '123456',
      );

      h.failRegister = true;

      await expectLater(finish(verified), throwsA(isA<DioException>()));

      h.failRegister = false;

      await expectLater(finish(verified), throwsStateError);

      expect(h.registerRequests, hasLength(1));
      expect(h.auth.signInCalls, 1);
    });
  });
}
