import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/firebase_registration_failure.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_info_controller.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 21);

  DioException httpError(int status, Map<String, dynamic> data) {
    final request = RequestOptions(path: '/auth/register');
    return DioException(
      requestOptions: request,
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: request,
        statusCode: status,
        data: data,
      ),
    );
  }

  test('maps Firebase wrong code without exposing original error', () {
    final failure = mapRegistrationError(
      FirebaseAuthException(code: 'invalid-verification-code'),
      now,
    );
    expect(failure, isA<OtpInvalid>());
    expect((failure as OtpInvalid).remaining, 2);
  });

  test('maps Firebase expiry and connectivity', () {
    expect(
      mapRegistrationError(FirebaseAuthException(code: 'session-expired'), now),
      isA<OtpExpired>(),
    );
    expect(
      mapRegistrationError(
        FirebaseAuthException(code: 'network-request-failed'),
        now,
      ),
      isA<Offline>(),
    );
  });

  test('maps snake case registration rate limit', () {
    final failure = mapRegistrationError(
      httpError(429, {'code': 'RATE_LIMITED', 'retry_after_seconds': 45}),
      now,
    );
    expect(failure, isA<RateLimited>());
    expect((failure as RateLimited).retryAfter, const Duration(seconds: 45));
  });

  test('maps rejected or inactive challenge to expiry', () {
    expect(mapRegistrationError(httpError(401, {}), now), isA<OtpExpired>());
    expect(
      mapRegistrationError(StateError('Registration challenge expired'), now),
      isA<OtpExpired>(),
    );
  });

  test('Firebase requires name and consent but defers shop setup', () {
    final form = RegisterInfoFormState(
      fullName: 'Test Owner',
      acceptedTermsAt: now,
      requiresShopInfo: false,
    );
    expect(form.isValid, isTrue);
    expect(form.copyWith(fullName: 'T').isValid, isFalse);
    expect(form.copyWith(restartRequired: true).isValid, isFalse);
  });

  test('fake registration continues to require shop information', () {
    final form = RegisterInfoFormState(
      fullName: 'Test Owner',
      acceptedTermsAt: now,
    );
    expect(form.isValid, isFalse);
    expect(form.copyWith(shopName: 'Test Shop').isValid, isTrue);
  });

  test('allows existing AuthFailure to pass through', () {
    const failure = Offline();
    expect(mapRegistrationError(failure, now), same(failure));
  });
}
