import 'dart:async';

import 'package:dt13_pos/features/auth/data/firebase_phone_auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/firebase_auth_test_double.dart';

void main() {
  late TestFirebaseAuth auth;
  late FirebasePhoneAuthService service;

  setUp(() {
    auth = TestFirebaseAuth();
    service = FirebasePhoneAuthService(auth);
  });

  test('normalizes Vietnamese phone number', () {
    expect(FirebasePhoneAuthService.toE164('0901234567'), '+84901234567');
  });

  test('rejects invalid phone numbers', () async {
    for (final phone in [
      '',
      '1234567890',
      '090123456',
      '09012345678',
      '090abcdefg',
    ]) {
      await expectLater(service.start(phone: phone), throwsFormatException);
    }

    expect(auth.verifyCalls, 0);
  });

  test('returns verification ID and resend token', () async {
    final result = await service.start(phone: '0901234567', resendToken: 10);

    expect(result, isA<PhoneOtpCodeSent>());

    final sent = result as PhoneOtpCodeSent;

    expect(sent.verificationId, 'test-verification-id');
    expect(sent.resendToken, 42);
    expect(auth.receivedPhone, '+84901234567');
    expect(auth.receivedResendToken, 10);
    expect(auth.signInCalls, 0);
  });

  test('handles automatic verification', () async {
    auth.mode = TestStartMode.automatic;

    final result = await service.start(phone: '0901234567');

    expect(result, isA<PhoneOtpAutoVerified>());
    expect(auth.signInCalls, 0);
  });

  test('allows manual OTP after auto retrieval timeout', () async {
    auth.mode = TestStartMode.retrievalTimeout;

    final result = await service.start(phone: '0901234567');

    expect(result, isA<PhoneOtpCodeSent>());

    final sent = result as PhoneOtpCodeSent;

    expect(sent.verificationId, 'timeout-verification-id');
    expect(sent.resendToken, isNull);
  });

  test('propagates Firebase verification failure', () async {
    auth.mode = TestStartMode.callbackError;

    await expectLater(
      service.start(phone: '0901234567'),
      throwsA(isA<FirebaseAuthException>()),
    );
  });

  test('propagates Firebase request failure', () async {
    auth.mode = TestStartMode.requestError;

    await expectLater(
      service.start(phone: '0901234567'),
      throwsA(isA<FirebaseAuthException>()),
    );
  });

  test('ignores duplicate completion callbacks', () async {
    auth.mode = TestStartMode.sentThenAutomatic;

    final result = await service.start(phone: '0901234567');

    expect(
      (result as PhoneOtpCodeSent).verificationId,
      'first-verification-id',
    );
    expect(auth.signInCalls, 0);
  });

  testWidgets('times out when Firebase never responds', (tester) async {
    auth.mode = TestStartMode.silent;

    final expectation = expectLater(
      service.start(phone: '0901234567'),
      throwsA(isA<TimeoutException>()),
    );

    await tester.pump(const Duration(seconds: 91));
    await expectation;
  });

  test('verifies OTP and returns fresh ID token', () async {
    final token = await service.verifyCode(
      verificationId: 'test-verification-id',
      smsCode: '123456',
    );

    expect(token, 'test-firebase-id-token');
    expect(auth.receivedCredential, isA<PhoneAuthCredential>());
    expect(auth.signInCalls, 1);
    expect(auth.signOutCalls, 1);
    expect((auth.testUser as TestUser).forceRefreshUsed, isTrue);
  });

  test('rejects invalid OTP without calling Firebase', () async {
    for (final code in ['12345', '1234567', 'abcdef', '']) {
      await expectLater(
        service.verifyCode(
          verificationId: 'test-verification-id',
          smsCode: code,
        ),
        throwsFormatException,
      );
    }

    expect(auth.signInCalls, 0);
    expect(auth.signOutCalls, 0);
  });

  test('exchanges automatic credential for ID token', () async {
    final token = await service.verifyAutomatic(
      PhoneOtpAutoVerified(auth.automaticCredential),
    );

    expect(token, 'test-firebase-id-token');
    expect(auth.receivedCredential, auth.automaticCredential);
    expect(auth.signOutCalls, 1);
  });

  test('rejects missing Firebase user', () async {
    auth.testUser = null;

    await expectLater(
      service.verifyCode(
        verificationId: 'test-verification-id',
        smsCode: '123456',
      ),
      throwsStateError,
    );

    expect(auth.signOutCalls, 1);
  });

  test('rejects null and empty ID tokens', () async {
    final user = auth.testUser as TestUser;

    for (final token in <String?>[null, '']) {
      user.token = token;

      await expectLater(
        service.verifyCode(
          verificationId: 'test-verification-id',
          smsCode: '123456',
        ),
        throwsStateError,
      );
    }

    expect(auth.signOutCalls, 2);
  });

  test('cleans up after sign-in failure', () async {
    auth.signInError = FirebaseAuthException(code: 'invalid-verification-code');

    await expectLater(
      service.verifyCode(
        verificationId: 'test-verification-id',
        smsCode: '123456',
      ),
      throwsA(isA<FirebaseAuthException>()),
    );

    expect(auth.signOutCalls, 1);
  });

  test('cleans up after token retrieval failure', () async {
    (auth.testUser as TestUser).tokenError = StateError(
      'Token retrieval failed',
    );

    await expectLater(
      service.verifyCode(
        verificationId: 'test-verification-id',
        smsCode: '123456',
      ),
      throwsStateError,
    );

    expect(auth.signOutCalls, 1);
  });

  test('does not return token when sign-out fails', () async {
    auth.signOutError = StateError('Sign-out failed');

    await expectLater(
      service.verifyCode(
        verificationId: 'test-verification-id',
        smsCode: '123456',
      ),
      throwsStateError,
    );

    expect(auth.signOutCalls, 1);
  });

  test('rejects concurrent credential exchanges', () async {
    final first = service.verifyCode(
      verificationId: 'test-verification-id',
      smsCode: '123456',
    );

    await expectLater(
      service.verifyCode(
        verificationId: 'test-verification-id',
        smsCode: '123456',
      ),
      throwsStateError,
    );

    expect(await first, 'test-firebase-id-token');
    expect(auth.signInCalls, 1);
    expect(auth.signOutCalls, 1);
  });
}
