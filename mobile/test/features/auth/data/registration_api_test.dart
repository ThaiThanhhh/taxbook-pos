import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/registration_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late RegistrationApi api;
  late List<RequestOptions> requests;
  late Map<String, dynamic> response;
  late int statusCode;

  const challengeId = '00000000-0000-4000-8000-000000000001';
  const phone = '0900000000';
  const fixtureAccess = 'fixture-access';
  const fixtureRefresh = 'fixture-refresh';
  const fixtureFirebase = 'fixture-firebase';

  Map<String, dynamic> challengeBody() => {
    'otp_required': true,
    'challenge_id': challengeId,
    'expires_at': '2026-12-21T12:05:00Z',
    'expires_in': 300,
    'resend_after_seconds': 30,
  };

  Map<String, dynamic> sessionBody() => {
    'access_token': fixtureAccess,
    'refresh_token': fixtureRefresh,
    'expires_in': 900,
    'account_id': 'fixture-account',
    'household_id': 'fixture-household',
    'role': 'OWNER',
    'onboarding_required': true,
  };

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1'));
    requests = [];
    response = challengeBody();
    statusCode = 200;

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              statusCode: statusCode,
              data: response,
            ),
          );
        },
      ),
    );

    api = RegistrationApi(dio);
  });

  tearDown(() {
    dio.close();
  });

  Future<RegistrationSessionResponse> register({String? taxCode}) =>
      api.register(
        phone: phone,
        fullName: 'Test User',
        pin: '135790',
        challengeId: challengeId,
        firebaseIdToken: fixtureFirebase,
        acceptedTermsAt: DateTime.utc(2026, 12, 21, 12),
        taxCode: taxCode,
      );

  test('Start registration uses correct endpoint and response', () async {
    final result = await api.start(phone: phone);

    expect(requests.single.method, 'POST');
    expect(requests.single.path, '/auth/register/start');
    expect(requests.single.data, {'phone': phone});
    expect(result.challengeId, challengeId);
    expect(result.expiresIn, 300);
    expect(result.resendAfterSeconds, 30);
    expect(result.expiresAt, DateTime.utc(2026, 12, 21, 12, 5));
  });

  test('Start registration sends optional device ID', () async {
    await api.start(phone: phone, deviceId: 'fixture-device');

    expect(requests.single.data, {
      'phone': phone,
      'device_id': 'fixture-device',
    });
  });

  test('Registration sends snake_case request without Bearer', () async {
    response = sessionBody();
    statusCode = 201;

    final result = await register(taxCode: '0123456789');

    expect(requests.single.method, 'POST');
    expect(requests.single.path, '/auth/register');
    expect(
      requests.single.headers.keys.any(
        (key) => key.toLowerCase() == 'authorization',
      ),
      isFalse,
    );

    expect(requests.single.data, {
      'phone': phone,
      'full_name': 'Test User',
      'pin': '135790',
      'challenge_id': challengeId,
      'firebase_id_token': fixtureFirebase,
      'accepted_terms_at': '2026-12-21T12:00:00.000Z',
      'tax_code': '0123456789',
    });

    expect(result.accessToken, fixtureAccess);
    expect(result.refreshToken, fixtureRefresh);
    expect(result.accountId, 'fixture-account');
    expect(result.householdId, 'fixture-household');
    expect(result.expiresIn, 900);
    expect(result.role, 'OWNER');
    expect(result.onboardingRequired, isTrue);
  });

  test('Registration omits optional tax code', () async {
    response = sessionBody();
    statusCode = 201;

    await register();

    expect(requests.single.data, isNot(contains('tax_code')));
  });

  test('Reject malformed registration challenge', () async {
    response.remove('challenge_id');

    await expectLater(api.start(phone: phone), throwsFormatException);
  });

  test('Reject invalid registration role', () async {
    response = sessionBody()..['role'] = 'STAFF';
    statusCode = 201;

    await expectLater(register(), throwsFormatException);
  });

  test('Reject missing onboarding requirement', () async {
    response = sessionBody()..remove('onboarding_required');
    statusCode = 201;

    await expectLater(register(), throwsFormatException);
  });

  test('Reject wrong registration success status', () async {
    response = sessionBody();
    statusCode = 200;

    await expectLater(register(), throwsFormatException);
  });
}
