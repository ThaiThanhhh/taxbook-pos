import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/token_storage.dart';

typedef SessionRefresher = Future<bool> Function();
typedef ScopedRefresher = Future<bool> Function(BearerSnapshot session);
typedef BearerCheck = void Function(String? access);

class AuthInterceptor extends Interceptor {
  AuthInterceptor(
    this._tokenStorage, {
    required this._dio,
    this._refresher,
    this._scopedRefresher,
    this._onSessionExpired,
  });

  static const skipAuthKey = 'skipAuth';
  static const checkKey = 'checkBearer';
  static const safeReplayKey = 'safeReplay';
  static const expectedLoginKey = 'expectedLogin';
  static const _retriedKey = 'authRetried';
  static const _scopeKey = 'authLoginId';
  final TokenStorage _tokenStorage;
  final Dio _dio;
  final SessionRefresher? _refresher;
  final ScopedRefresher? _scopedRefresher;
  final void Function()? _onSessionExpired;
  final _flights = <String, Future<bool>>{};
  String? _rejectedAuth;

  bool _skip(RequestOptions options) =>
      options.extra[skipAuthKey] == true ||
      options.uri.path.endsWith('/auth/refresh');

  Future<BearerSnapshot?> _snapshot() async {
    final storage = _tokenStorage;
    if (storage is ScopedTokenStorage) return storage.readBearer();
    final token = await storage.readAccessToken();
    return token == null || token.isEmpty ? null : (access: token, loginId: '');
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (_skip(options)) return handler.next(options);
    try {
      final session = await _snapshot();
      final expected = options.extra[expectedLoginKey];
      if (expected != null && session?.loginId != expected) {
        return handler.reject(
          DioException(requestOptions: options, type: DioExceptionType.cancel),
        );
      }
      final check = options.extra[checkKey] as BearerCheck?;
      check?.call(session?.access);
      if (options.extra[_retriedKey] == true &&
          (session == null ||
              session.loginId != options.extra[_scopeKey] ||
              options.headers['Authorization'] == 'Bearer ${session.access}')) {
        return handler.reject(
          DioException(requestOptions: options, type: DioExceptionType.cancel),
        );
      }
      if (session != null) {
        options.extra[_scopeKey] = session.loginId;
        options.headers['Authorization'] = 'Bearer ${session.access}';
      }
      handler.next(options);
    } on Exception catch (e) {
      handler.reject(DioException(requestOptions: options, error: e));
    }
  }

  bool _safe(RequestOptions options) {
    final Object? body = options.data;
    if ((body != null &&
            body is! String &&
            body is! Map &&
            body is! List &&
            body is! num &&
            body is! bool) ||
        options.cancelToken?.isCancelled == true) {
      return false;
    }
    final keyed = options.headers.entries.any(
      (h) =>
          h.key.toLowerCase() == 'idempotency-key' &&
          h.value is String &&
          (h.value as String).trim().isNotEmpty,
    );
    return const {'GET', 'HEAD', 'OPTIONS'}.contains(options.method) ||
        options.extra[safeReplayKey] == true ||
        keyed;
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    if (err.response?.statusCode != 401 ||
        _skip(options) ||
        (_refresher == null && _scopedRefresher == null) ||
        options.extra[_retriedKey] == true ||
        !_safe(options)) {
      return handler.next(err);
    }
    try {
      final sent = options.headers['Authorization'];
      final current = await _snapshot();
      if (current == null ||
          current.loginId != options.extra[_scopeKey] ||
          sent == null ||
          sent == _rejectedAuth) {
        return handler.next(err);
      }
      if (sent == 'Bearer ${current.access}') {
        final ok = await _flights.putIfAbsent(current.loginId, () async {
          try {
            final refreshed =
                await (_scopedRefresher?.call(current) ?? _refresher!());
            if (!refreshed) {
              _rejectedAuth = sent as String;
              _onSessionExpired?.call();
            }
            return refreshed;
          } finally {
            _flights.removeWhere((key, _) => key == current.loginId);
          }
        });
        if (!ok) return handler.next(err);
      }
      if (options.cancelToken?.isCancelled == true) return handler.next(err);
      options.extra[_retriedKey] = true;
      return handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      return handler.next(e);
    } on Exception catch (e) {
      return handler.next(err.copyWith(error: e));
    }
  }
}
