import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/login_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Dio createDio(Map<String, dynamic> body) {
    final dio = Dio(BaseOptions(baseUrl: 'https://taxbook.invalid'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: body,
              ),
            );
          },
        ),
      );
    addTearDown(() => dio.close(force: true));
    return dio;
  }

  Map<String, dynamic> challenge() => {
    'otp_required': true,
    'challenge_id': '00000000-0000-4000-8000-000000000001',
    'expires_at': '2026-12-22T01:00:00.000Z',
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
      'phone': '0901234567',
      'full_name': 'Test User',
      'role': 'OWNER',
      'householdSetupDone': false,
    },
  };

  test('posts login fields and parses a strict challenge', () async {
    final dio = createDio(challenge());
    final api = LoginApi(dio);

    final result = await api.login(
      phone: '0901234567',
      pin: '246810',
      deviceId: 'device-1',
    );

    expect(result.challengeId, '00000000-0000-4000-8000-000000000001');
    expect(result.expiresAt.isUtc, isTrue);
    expect(result.expiresIn, 300);
  });

  test('parses backend verification into AuthSession and AuthUser', () async {
    final dio = createDio(verified());
    final api = LoginApi(dio);

    final result = await api.verifyOtp(
      challengeId: 'challenge-1',
      firebaseIdToken: 'fake-firebase-proof',
    );
    final session = result.toSession(DateTime.utc(2026, 12, 22));

    expect(result.householdId, 'household-1');
    expect(session.accessToken, 'access-token');
    expect(session.user.id, 'account-1');
    expect(session.user.phone, '0901234567');
    expect(session.user.fullName, 'Test User');
    expect(session.user.householdSetupDone, isFalse);
    expect(session.user.isOwner, isTrue);
  });

  test('rejects missing or nullable full_name', () {
    final body = verified()..['user'] = {...verified()['user'] as Map<String, dynamic>, 'full_name': null};

    expect(
      () => LoginVerificationResponse.fromJson(body),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects mismatched role and invalid onboarding type', () {
    final roleMismatch = verified()
      ..['user'] = {...verified()['user'] as Map<String, dynamic>, 'role': 'STAFF'};
    final invalidSetup = verified()
      ..['user'] = {
        ...verified()['user'] as Map<String, dynamic>,
        'householdSetupDone': 'false',
      };

    expect(
      () => LoginVerificationResponse.fromJson(roleMismatch),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => LoginVerificationResponse.fromJson(invalidSetup),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects challenge without otp_required', () {
    final body = challenge()..['otp_required'] = false;

    expect(
      () => LoginChallengeResponse.fromJson(body),
      throwsA(isA<FormatException>()),
    );
  });
}
