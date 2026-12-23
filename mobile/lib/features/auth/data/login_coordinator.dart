import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/auth_failure_mapper.dart';
import 'package:dt13_pos/features/auth/data/firebase_phone_auth_service.dart';
import 'package:dt13_pos/features/auth/data/login_api.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:firebase_auth/firebase_auth.dart';

const _loginResendCooldown = Duration(seconds: 30);

final class LoginAttempt {
  LoginAttempt._({
    required this.phone,
    required this.challenge,
    required this.otp,
    required this.resendAvailableAt,
  });

  final String phone;
  final LoginChallengeResponse challenge;
  final PhoneOtpStart otp;
  final DateTime resendAvailableAt;

  bool isExpired(DateTime nowUtc) => !nowUtc.isBefore(challenge.expiresAt);

  LoginAttempt copyWith({
    required PhoneOtpStart otp,
    required DateTime resendAvailableAt,
  }) => LoginAttempt._(
    phone: phone,
    challenge: challenge,
    otp: otp,
    resendAvailableAt: resendAvailableAt,
  );

  @override
  String toString() => 'LoginAttempt(***)';
}

final class LoginCoordinator {
  LoginCoordinator({
    required this.api,
    required this.phoneAuth,
    required this.nowUtc,
  });

  final LoginApi api;
  final PhoneOtpService phoneAuth;
  final DateTime Function() nowUtc;

  LoginAttempt? _activeAttempt;
  bool _busy = false;
  int _generation = 0;

  bool isActive(LoginAttempt attempt) => identical(attempt, _activeAttempt);

  void _check(int generation) {
    if (generation != _generation) throw const SessionExpired();
  }

  Future<LoginAttempt> start({
    required String phone,
    required String pin,
    String? deviceId,
  }) async {
    _ensureIdle();
    _activeAttempt = null;
    _validateInput(phone, pin);
    final generation = _generation;
    _busy = true;

    try {
      // The PIN is passed directly to the backend and is not retained.
      final challenge = await api.login(
        phone: phone,
        pin: pin,
        deviceId: deviceId,
      );
      _check(generation);
      final now = _utcNow();
      if (!now.isBefore(challenge.expiresAt)) {
        throw const OtpExpired();
      }

      final otp = await phoneAuth.start(phone: phone);
      _check(generation);
      final attempt = LoginAttempt._(
        phone: phone,
        challenge: challenge,
        otp: otp,
        resendAvailableAt: _utcNow().add(_loginResendCooldown),
      );
      if (attempt.isExpired(_utcNow())) {
        throw const OtpExpired();
      }

      _activeAttempt = attempt;
      return attempt;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        _mapError(error, phase: _LoginPhase.start),
        stackTrace,
      );
    } finally {
      if (generation == _generation) _busy = false;
    }
  }

  Future<LoginAttempt> resend(LoginAttempt attempt) async {
    _ensureIdle();
    _requireActive(attempt);
    final now = _utcNow();
    if (attempt.isExpired(now)) {
      _activeAttempt = null;
      throw const OtpExpired();
    }
    if (now.isBefore(attempt.resendAvailableAt)) {
      throw RateLimited(retryAfter: attempt.resendAvailableAt.difference(now));
    }

    final generation = _generation;
    _busy = true;
    try {
      final resendToken = switch (attempt.otp) {
        PhoneOtpCodeSent(:final resendToken) => resendToken,
        PhoneOtpAutoVerified() => null,
      };
      final otp = await phoneAuth.start(
        phone: attempt.phone,
        resendToken: resendToken,
      );
      _check(generation);
      if (attempt.isExpired(_utcNow())) {
        _activeAttempt = null;
        throw const OtpExpired();
      }
      final replacement = attempt.copyWith(
        otp: otp,
        resendAvailableAt: _utcNow().add(_loginResendCooldown),
      );
      _activeAttempt = replacement;
      return replacement;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        _mapError(error, phase: _LoginPhase.start),
        stackTrace,
      );
    } finally {
      if (generation == _generation) _busy = false;
    }
  }

  Future<AuthSession> verify({
    required LoginAttempt attempt,
    String? smsCode,
  }) async {
    _ensureIdle();
    _requireActive(attempt);
    if (attempt.isExpired(_utcNow())) {
      _activeAttempt = null;
      throw const OtpExpired();
    }

    final generation = _generation;
    _busy = true;
    try {
      final token = switch (attempt.otp) {
        PhoneOtpCodeSent(:final verificationId) => await phoneAuth.verifyCode(
          verificationId: verificationId,
          smsCode: smsCode ?? (throw const FormatException('OTP is required')),
        ),
        PhoneOtpAutoVerified automatic => await phoneAuth.verifyAutomatic(
          automatic,
        ),
      };

      _check(generation);
      if (attempt.isExpired(_utcNow())) {
        _activeAttempt = null;
        throw const OtpExpired();
      }

      // Never retry a backend verification with a token/challenge that may
      // already have been accepted. Both credentials remain RAM-only.
      _activeAttempt = null;
      final response = await api.verifyOtp(
        challengeId: attempt.challenge.challengeId,
        firebaseIdToken: token,
      );
      _check(generation);
      if (response.user.phone != attempt.phone) throw const SessionExpired();
      return response.toSession(_utcNow());
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        _mapError(error, phase: _LoginPhase.verify),
        stackTrace,
      );
    } finally {
      if (generation == _generation) _busy = false;
    }
  }

  void discard() {
    _generation++;
    _busy = false;
    _activeAttempt = null;
  }

  DateTime _utcNow() {
    final value = nowUtc();
    if (!value.isUtc) {
      throw StateError('Login clock must return UTC');
    }
    return value;
  }

  void _ensureIdle() {
    if (_busy) {
      throw StateError('Login operation in progress');
    }
  }

  void _requireActive(LoginAttempt attempt) {
    if (!identical(_activeAttempt, attempt)) {
      throw StateError('Login attempt is no longer active');
    }
  }

  void _validateInput(String phone, String pin) {
    FirebasePhoneAuthService.toE164(phone);
    if (!RegExp(r'^[0-9]{6}$').hasMatch(pin)) {
      throw const FormatException('Invalid PIN');
    }
  }

  AuthFailure _mapError(Object error, {required _LoginPhase phase}) {
    if (error is AuthFailure) return error;
    if (error is FirebaseAuthException) {
      return switch (error.code) {
        'invalid-verification-code' => const OtpInvalid(remaining: 0),
        'session-expired' ||
        'invalid-verification-id' ||
        'code-expired' => const OtpExpired(),
        'network-request-failed' => const Offline(),
        _ => const Unknown(),
      };
    }
    if (error is DioException) {
      if (phase == _LoginPhase.start &&
          (error.response?.statusCode == 400 ||
              error.response?.statusCode == 401 ||
              error.response?.statusCode == 422)) {
        // One generic result deliberately covers unknown phone and bad PIN.
        return const PinInvalid(attemptsLeft: 0);
      }
      if (phase == _LoginPhase.verify && error.response?.statusCode == 410) {
        return const OtpExpired();
      }
      if (phase == _LoginPhase.verify && error.response?.statusCode == 401) {
        return const SessionExpired();
      }
      return mapDioError(error, _utcNow());
    }
    if (error is FormatException || error is TypeError) return const Unknown();
    if (error is StateError &&
        error.message == 'Login attempt is no longer active') {
      return const Unknown();
    }
    return const Unknown();
  }
}

enum _LoginPhase { start, verify }
