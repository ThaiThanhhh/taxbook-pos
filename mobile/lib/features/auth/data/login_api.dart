import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';

final class LoginChallengeResponse {
  const LoginChallengeResponse({
    required this.challengeId,
    required this.expiresAt,
    required this.expiresIn,
  });

  factory LoginChallengeResponse.fromJson(Map<String, dynamic> json) {
    if (json['otp_required'] != true) {
      throw const FormatException('Invalid login challenge response');
    }

    final challengeId = _requiredString(json, 'challenge_id');
    final expiresAt = _requiredUtcTimestamp(json, 'expires_at');
    final expiresIn = _positiveInt(json, 'expires_in');

    return LoginChallengeResponse(
      challengeId: challengeId,
      expiresAt: expiresAt,
      expiresIn: expiresIn,
    );
  }

  final String challengeId;
  final DateTime expiresAt;
  final int expiresIn;
}

final class LoginVerificationResponse {
  const LoginVerificationResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.householdId,
    required this.role,
    required this.user,
  });

  factory LoginVerificationResponse.fromJson(Map<String, dynamic> json) {
    final role = _requiredRole(json, 'role');
    final householdId = _requiredString(json, 'household_id');
    final userJson = json['user'];

    if (userJson is! Map<String, dynamic>) {
      throw const FormatException('Invalid login user response');
    }

    final userRole = _requiredRole(userJson, 'role');
    final id = _requiredString(userJson, 'id');
    final phone = _requiredPhone(userJson, 'phone');
    final fullName = _requiredString(userJson, 'full_name');
    final householdSetupDone = userJson['householdSetupDone'];

    if (userRole != role || householdSetupDone is! bool) {
      throw const FormatException('Invalid login user response');
    }

    return LoginVerificationResponse(
      accessToken: _requiredString(json, 'access_token'),
      refreshToken: _requiredString(json, 'refresh_token'),
      expiresIn: _positiveInt(json, 'expires_in'),
      householdId: householdId,
      role: role,
      user: AuthUser(
        id: id,
        phone: phone,
        fullName: fullName,
        householdSetupDone: householdSetupDone,
        isOwner: role == 'OWNER',
      ),
    );
  }

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
  final String householdId;
  final String role;
  final AuthUser user;

  AuthSession toSession(DateTime nowUtc) {
    if (!nowUtc.isUtc) {
      throw ArgumentError.value(nowUtc, 'nowUtc', 'Must be UTC');
    }

    return AuthSession(
      householdConfirmed: true,
      householdId: householdId,
      role: role,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: nowUtc.add(Duration(seconds: expiresIn)),
      user: user,
    );
  }
}

final class LoginApi {
  const LoginApi(this._dio);

  final Dio _dio;

  Future<LoginChallengeResponse> login({
    required String phone,
    required String pin,
    String? deviceId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/login',
      data: <String, dynamic>{
        'phone': phone,
        'pin': pin,
        'device_id': ?deviceId,
      },
    );

    final body = response.data;
    if (body == null) {
      throw const FormatException('Invalid login challenge response');
    }

    return LoginChallengeResponse.fromJson(body);
  }

  Future<LoginVerificationResponse> verifyOtp({
    required String challengeId,
    required String firebaseIdToken,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/otp/verify',
      data: <String, dynamic>{
        'challenge_id': challengeId,
        'firebase_id_token': firebaseIdToken,
      },
    );

    final body = response.data;
    if (body == null) {
      throw const FormatException('Invalid login verification response');
    }

    return LoginVerificationResponse.fromJson(body);
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('Invalid login response field: $key');
  }
  return value;
}

String _requiredPhone(Map<String, dynamic> json, String key) {
  final value = _requiredString(json, key);
  if (!RegExp(r'^0[0-9]{9}$').hasMatch(value)) {
    throw FormatException('Invalid login response field: $key');
  }
  return value;
}

DateTime _requiredUtcTimestamp(Map<String, dynamic> json, String key) {
  final value = _requiredString(json, key);
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) {
    throw FormatException('Invalid login response field: $key');
  }
  return parsed;
}

int _positiveInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int || value <= 0) {
    throw FormatException('Invalid login response field: $key');
  }
  return value;
}

String _requiredRole(Map<String, dynamic> json, String key) {
  final value = _requiredString(json, key);
  const roles = {'OWNER', 'STAFF', 'ACCOUNTANT', 'ADMIN'};
  if (!roles.contains(value)) {
    throw FormatException('Invalid login response field: $key');
  }
  return value;
}
