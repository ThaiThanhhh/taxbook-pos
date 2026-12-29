import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/auth_interceptor.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/auth/domain/entities/access_identity.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/onboarding/data/household_dto.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/domain/household.dart';

HouseholdFailure _failure(DioException e) {
  final cause = e.error;
  if (cause is Offline) return HouseholdFailure.offline;
  if (cause is RefreshServerFailure) return HouseholdFailure.server;
  if (cause is SessionChanged) return HouseholdFailure.sessionMismatch;
  if (cause is RotationUncertain || cause is SessionStorageFailure) {
    return HouseholdFailure.unknown;
  }
  if (cause is HouseholdFailure) return cause;
  if (cause is FormatException) return HouseholdFailure.malformed;
  return switch (e.type) {
    DioExceptionType.cancel => HouseholdFailure.cancelled,
    DioExceptionType.connectionError => HouseholdFailure.offline,
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout ||
    DioExceptionType.transformTimeout => HouseholdFailure.timeout,
    _ => switch (e.response?.statusCode) {
      401 => HouseholdFailure.unauthenticated,
      403 => HouseholdFailure.forbidden,
      404 => HouseholdFailure.notFound,
      422 => HouseholdFailure.validation,
      final int status when status >= 500 => HouseholdFailure.server,
      _ => HouseholdFailure.unknown,
    },
  };
}

final class HouseholdApi {
  HouseholdApi(
    this._dio,
    this._tokens,
    this._account, {
    String? householdId,
    this._loginId,
  }) : _boundId = householdId;

  final String? _loginId;
  final Dio _dio;
  final TokenStorage _tokens;
  final String _account;
  final _cancel = CancelToken();
  String? _boundId;

  void dispose() {
    _cancel.cancel();
  }

  String _check(String? token) {
    if (_cancel.isCancelled) throw HouseholdFailure.cancelled;
    final identity = accessIdentity(token);
    if (identity == null) throw HouseholdFailure.unauthenticated;
    if (identity.account != _account) throw HouseholdFailure.sessionMismatch;
    final id = identity.household;
    _boundId ??= id;
    if (_boundId != id) throw HouseholdFailure.sessionMismatch;
    return id;
  }

  Future<String> _current() async {
    final tokens = _tokens;
    if (tokens is ScopedTokenStorage) {
      final snapshot = await tokens.readBearer();
      if (_loginId != null && snapshot?.loginId != _loginId) {
        throw HouseholdFailure.sessionMismatch;
      }
      return _check(snapshot?.access);
    }
    return _check(await tokens.readAccessToken());
  }

  Future<Household> read() => _request();
  Future<Household> complete(BusinessSetup setup) => _request(setup);

  Future<Household> _request([BusinessSetup? setup]) async {
    const path = '/households/me';
    try {
      if (_cancel.isCancelled) throw HouseholdFailure.cancelled;
      final id = await _current();
      final options = Options(
        extra: {
          AuthInterceptor.checkKey: _check,
          AuthInterceptor.safeReplayKey: true,
          if (_loginId != null) AuthInterceptor.expectedLoginKey: _loginId,
        },
      );
      final response = setup == null
          ? await _dio.get<Object?>(
              path,
              options: options,
              cancelToken: _cancel,
            )
          : await _dio.put<Object?>(
              '$path/onboarding',
              data: onboardingBody(setup),
              options: options,
              cancelToken: _cancel,
            );
      await _current();
      if (response.statusCode != 200) throw HouseholdFailure.malformed;
      final result = parseHousehold(response.data, id);
      if (setup != null && !result.householdSetupDone) {
        throw HouseholdFailure.malformed;
      }
      return result;
    } on DioException catch (e) {
      throw _failure(e);
    } on HouseholdFailure {
      rethrow;
    } on Exception {
      throw HouseholdFailure.unknown;
    }
  }
}
