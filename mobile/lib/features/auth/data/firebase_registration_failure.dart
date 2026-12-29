import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/auth_failure_mapper.dart';
import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Maps registration errors without exposing tokens, PINs, or raw responses.
AuthFailure mapRegistrationError(Object error, DateTime nowUtc) {
  if (error is AuthFailure) return error;
  if (error is FirebaseAuthException) {
    return switch (error.code) {
      'invalid-verification-code' => const OtpInvalid(
        remaining: OtpPolicy.maxAttempts - 1,
      ),
      'session-expired' ||
      'invalid-verification-id' ||
      'code-expired' => const OtpExpired(),
      'network-request-failed' => const Offline(),
      _ => const Unknown(),
    };
  }
  if (error is DioException) {
    if (error.response?.statusCode == 429) {
      final body = error.response?.data;
      if (body is Map<String, dynamic>) {
        final inner = body['error'];
        final seconds = inner is Map<String, dynamic>
            ? inner['retry_after_seconds'] ?? body['retry_after_seconds']
            : body['retry_after_seconds'];
        if (seconds is int && seconds > 0) {
          return RateLimited(retryAfter: Duration(seconds: seconds));
        }
      }
    }
    if (error.response?.statusCode == 401) return const OtpExpired();
    if (error.response?.statusCode == 409) return const PhoneExists();
    return mapDioError(error, nowUtc);
  }
  if (error is StateError &&
      (error.message == 'Registration challenge expired' ||
          error.message == 'Registration attempt is no longer active' ||
          error.message == 'Verified attempt is no longer active')) {
    return const OtpExpired();
  }
  return const Unknown();
}

Future<T> runRegistration<T>(Future<T> Function() run, DateTime nowUtc) async {
  try {
    return await run();
  } on Exception catch (error) {
    throw mapRegistrationError(error, nowUtc);
  } on StateError catch (error) {
    throw mapRegistrationError(error, nowUtc);
  }
}
