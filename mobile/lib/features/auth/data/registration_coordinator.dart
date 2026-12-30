import 'package:dt13_pos/features/auth/data/firebase_phone_auth_service.dart';
import 'package:dt13_pos/features/auth/data/registration_api.dart';

final class RegistrationAttempt {
  RegistrationAttempt._({
    required this.phone,
    required this.challenge,
    required this.otp,
    required this._deviceId,
    required this._clock,
  });

  final String phone;
  final RegistrationChallengeResponse challenge;
  final PhoneOtpStart otp;

  final String? _deviceId;
  final Stopwatch _clock;

  bool get isExpired =>
      _clock.elapsed >= Duration(seconds: challenge.expiresIn);

  @override
  String toString() => 'RegistrationAttempt(***)';
}

final class VerifiedRegistrationAttempt {
  VerifiedRegistrationAttempt._(this._attempt);

  final RegistrationAttempt _attempt;

  String get phone => _attempt.phone;
  bool get isExpired => _attempt.isExpired;

  @override
  String toString() => 'VerifiedRegistrationAttempt(***)';
}

final class RegistrationCoordinator {
  RegistrationCoordinator({required this._api, required this._phoneAuth});

  final RegistrationApi _api;
  final FirebasePhoneAuthService _phoneAuth;

  RegistrationAttempt? _activeAttempt;
  VerifiedRegistrationAttempt? _verifiedAttempt;
  String? _firebaseIdToken;
  bool _busy = false;

  Future<RegistrationAttempt> start({required String phone, String? deviceId}) {
    return _begin(phone: phone, deviceId: deviceId);
  }

  Future<RegistrationAttempt> resend(RegistrationAttempt attempt) async {
    _ensureIdle();
    _requireActive(attempt);

    final otp = attempt.otp;

    return _begin(
      phone: attempt.phone,
      deviceId: attempt._deviceId,
      resendToken: otp is PhoneOtpCodeSent ? otp.resendToken : null,
    );
  }

  Future<RegistrationAttempt> _begin({
    required String phone,
    String? deviceId,
    int? resendToken,
  }) async {
    _ensureIdle();
    FirebasePhoneAuthService.toE164(phone);

    _busy = true;

    try {
      final clock = Stopwatch()..start();

      final challenge = await _api.start(phone: phone, deviceId: deviceId);

      _activeAttempt = null;
      _clearVerified();

      await Future<void>.delayed(const Duration(milliseconds: 1100));

      if (clock.elapsed >= Duration(seconds: challenge.expiresIn)) {
        throw StateError('Registration challenge expired');
      }

      final otp = await _phoneAuth.start(
        phone: phone,
        resendToken: resendToken,
      );

      final attempt = RegistrationAttempt._(
        phone: phone,
        challenge: challenge,
        otp: otp,
        deviceId: deviceId,
        clock: clock,
      );

      if (attempt.isExpired) {
        throw StateError('Registration challenge expired');
      }

      _activeAttempt = attempt;

      return attempt;
    } finally {
      _busy = false;
    }
  }

  Future<VerifiedRegistrationAttempt> verifyOtp({
    required RegistrationAttempt attempt,
    String? smsCode,
  }) async {
    _ensureIdle();
    _requireActive(attempt);

    _busy = true;

    try {
      return await _verify(attempt, smsCode);
    } finally {
      _busy = false;
    }
  }

  Future<VerifiedRegistrationAttempt> _verify(
    RegistrationAttempt attempt,
    String? smsCode,
  ) async {
    if (attempt.isExpired) {
      throw StateError('Registration challenge expired');
    }

    final token = switch (attempt.otp) {
      PhoneOtpCodeSent(:final verificationId) => await _phoneAuth.verifyCode(
        verificationId: verificationId,
        smsCode: smsCode ?? (throw const FormatException('OTP is required')),
      ),
      PhoneOtpAutoVerified automatic => await _phoneAuth.verifyAutomatic(
        automatic,
      ),
    };

    _activeAttempt = null;

    if (attempt.isExpired) {
      throw StateError('Registration challenge expired');
    }

    final verified = VerifiedRegistrationAttempt._(attempt);

    _verifiedAttempt = verified;
    _firebaseIdToken = token;

    return verified;
  }

  Future<RegistrationSessionResponse> completeVerified({
    required VerifiedRegistrationAttempt verified,
    required String fullName,
    required String pin,
    required DateTime acceptedTermsAt,
    String? taxCode,
  }) async {
    _ensureIdle();
    _requireVerified(verified);
    _validateDetails(fullName, pin);

    _busy = true;

    try {
      return await _register(
        verified: verified,
        fullName: fullName,
        pin: pin,
        acceptedTermsAt: acceptedTermsAt,
        taxCode: taxCode,
      );
    } finally {
      _busy = false;
    }
  }

  Future<RegistrationSessionResponse> complete({
    required RegistrationAttempt attempt,
    required String fullName,
    required String pin,
    required DateTime acceptedTermsAt,
    String? smsCode,
    String? taxCode,
  }) async {
    _ensureIdle();
    _requireActive(attempt);
    _validateDetails(fullName, pin);

    _busy = true;

    try {
      final verified = await _verify(attempt, smsCode);

      return await _register(
        verified: verified,
        fullName: fullName,
        pin: pin,
        acceptedTermsAt: acceptedTermsAt,
        taxCode: taxCode,
      );
    } finally {
      _busy = false;
    }
  }

  Future<RegistrationSessionResponse> _register({
    required VerifiedRegistrationAttempt verified,
    required String fullName,
    required String pin,
    required DateTime acceptedTermsAt,
    String? taxCode,
  }) async {
    _requireVerified(verified);

    final token = _firebaseIdToken!;

    _clearVerified();

    if (verified.isExpired) {
      throw StateError('Registration challenge expired');
    }

    return _api.register(
      phone: verified.phone,
      fullName: fullName.trim(),
      pin: pin,
      acceptedTermsAt: acceptedTermsAt,
      taxCode: taxCode,
      challengeId: verified._attempt.challenge.challengeId,
      firebaseIdToken: token,
    );
  }

  void discard() {
    _ensureIdle();
    _activeAttempt = null;
    _clearVerified();
  }

  void _clearVerified() {
    _verifiedAttempt = null;
    _firebaseIdToken = null;
  }

  void _ensureIdle() {
    if (_busy) {
      throw StateError('Registration operation in progress');
    }
  }

  void _requireActive(RegistrationAttempt attempt) {
    if (!identical(_activeAttempt, attempt)) {
      throw StateError('Registration attempt is no longer active');
    }
  }

  void _requireVerified(VerifiedRegistrationAttempt attempt) {
    if (!identical(_verifiedAttempt, attempt) || _firebaseIdToken == null) {
      throw StateError('Verified attempt is no longer active');
    }
  }

  void _validateDetails(String fullName, String pin) {
    if (fullName.trim().isEmpty) {
      throw const FormatException('Full name is required');
    }

    if (pin.length != 6 || !RegExp(r'^[0-9]{6}$').hasMatch(pin)) {
      throw const FormatException('Invalid PIN');
    }
  }
}
