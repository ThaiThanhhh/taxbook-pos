import 'package:dio/dio.dart';
import 'package:dt13_pos/features/auth/data/auth_failure_mapper.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AuthFailure map(String path, int status, String code) {
    final request = RequestOptions(path: path);
    return mapDioError(
      DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: request,
          statusCode: status,
          data: {'error': {'code': code}},
        ),
      ),
      DateTime.utc(2026),
    );
  }

  test('identifies login service unavailability', () {
    expect(
      map('/auth/login', 503, 'PROVIDER_UNAVAILABLE'),
      isA<AuthServiceUnavailable>(),
    );
  });

  for (final action in ['request', 'confirm']) {
    test('distinguishes an unsupported PIN reset from an unknown phone', () {
      final path = '/auth/pin/reset/$action';
      expect(map(path, 404, 'NOT_FOUND'), isA<PinResetUnavailable>());
      expect(map(path, 404, 'PHONE_NOT_FOUND'), isA<PhoneNotFound>());
    });
  }
}
