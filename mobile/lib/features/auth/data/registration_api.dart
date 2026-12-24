import 'package:dio/dio.dart';

final class RegistrationChallengeResponse {
  const RegistrationChallengeResponse({
    required this.challengeId,
    required this.expiresAt,
    required this.expiresIn,
    required this.resendAfterSeconds,
  });

  final String challengeId;
  final DateTime expiresAt;
  final int expiresIn;
  final int resendAfterSeconds;

  factory RegistrationChallengeResponse.fromJson(Map<String, dynamic> json) {
    final id = json['challenge_id'];
    final expiry = json['expires_at'];
    final expiresIn = json['expires_in'];
    final resend = json['resend_after_seconds'];

    if (json['otp_required'] != true ||
        id is! String ||
        id.isEmpty ||
        expiry is! String ||
        expiresIn is! int ||
        expiresIn <= 0 ||
        resend is! int ||
        resend <= 0) {
      throw const FormatException('Invalid registration challenge response');
    }

    final expiresAt = DateTime.tryParse(expiry);

    if (expiresAt == null) {
      throw const FormatException('Invalid registration expiry');
    }

    return RegistrationChallengeResponse(
      challengeId: id,
      expiresAt: expiresAt.toUtc(),
      expiresIn: expiresIn,
      resendAfterSeconds: resend,
    );
  }
}

final class RegistrationSessionResponse {
  const RegistrationSessionResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.accountId,
    required this.householdId,
    required this.role,
    required this.onboardingRequired,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final String accountId;
  final String householdId;
  final String role;
  final bool onboardingRequired;

  factory RegistrationSessionResponse.fromJson(Map<String, dynamic> json) {
    String requiredString(String key) {
      final value = json[key];

      if (value is! String || value.isEmpty) {
        throw const FormatException('Invalid registration session response');
      }

      return value;
    }

    final expiresIn = json['expires_in'];

    if (expiresIn is! int ||
        expiresIn <= 0 ||
        json['role'] != 'OWNER' ||
        json['onboarding_required'] != true) {
      throw const FormatException('Invalid registration session response');
    }

    return RegistrationSessionResponse(
      accessToken: requiredString('access_token'),
      refreshToken: requiredString('refresh_token'),
      expiresIn: expiresIn,
      accountId: requiredString('account_id'),
      householdId: requiredString('household_id'),
      role: 'OWNER',
      onboardingRequired: true,
    );
  }

  @override
  String toString() => 'RegistrationSessionResponse(***)';
}

final class RegistrationApi {
  const RegistrationApi(this._dio);

  final Dio _dio;

  Future<RegistrationChallengeResponse> start({
    required String phone,
    String? deviceId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/register/start',
      data: <String, dynamic>{'phone': phone, 'device_id': ?deviceId},
    );

    final data = response.data;

    if (response.statusCode != 200 || data == null) {
      throw const FormatException('Invalid registration start response');
    }

    return RegistrationChallengeResponse.fromJson(data);
  }

  Future<RegistrationSessionResponse> register({
    required String phone,
    required String fullName,
    required String pin,
    required String challengeId,
    required String firebaseIdToken,
    required DateTime acceptedTermsAt,
    String? taxCode,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/register',
      data: <String, dynamic>{
        'phone': phone,
        'full_name': fullName,
        'pin': pin,
        'challenge_id': challengeId,
        'firebase_id_token': firebaseIdToken,
        'accepted_terms_at': acceptedTermsAt.toUtc().toIso8601String(),
        if (taxCode != null && taxCode.isNotEmpty) 'tax_code': taxCode,
      },
    );

    final data = response.data;

    if (response.statusCode != 201 || data == null) {
      throw const FormatException('Invalid registration response');
    }

    return RegistrationSessionResponse.fromJson(data);
  }
}
