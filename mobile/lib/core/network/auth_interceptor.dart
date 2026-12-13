import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/token_storage.dart';

/// Làm mới phiên. Trả `true` khi đã lưu token mới, `false` khi phiên đã chết
/// (máy chủ từ chối refresh token). Ném lỗi khi chỉ là sự cố tạm (mất mạng):
/// lúc đó interceptor giữ nguyên phiên, không đăng xuất.
typedef SessionRefresher = Future<bool> Function();

/// Gắn `Authorization: Bearer <token>` cho mọi request (khớp `bearerAuth`
/// trong api/openapi.yaml). Request không cần token (vd. /auth/*) đặt
/// `Options(extra: {AuthInterceptor.skipAuthKey: true})`.
///
/// Khi nhận 401: làm mới phiên ĐÚNG MỘT LẦN dù nhiều request cùng lỗi
/// (chúng dùng chung một lần refresh), rồi gửi lại request đó một lần.
/// Refresh thất bại → [onSessionExpired] (đăng xuất).
class AuthInterceptor extends Interceptor {
  AuthInterceptor(
    this._tokenStorage, {
    required this._dio,
    this._refresher,
    this._onSessionExpired,
  });

  static const String skipAuthKey = 'skipAuth';
  static const String _retriedKey = 'authRetried';

  final TokenStorage _tokenStorage;
  final Dio _dio;
  final SessionRefresher? _refresher;
  final void Function()? _onSessionExpired;

  Future<bool>? _refreshing;

  /// Giá trị `Authorization` đã bị từ chối và refresh cũng thất bại.
  String? _rejectedAuth;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra[skipAuthKey] != true) {
      final token = await _tokenStorage.readAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final refresher = _refresher;
    if (err.response?.statusCode != 401 ||
        refresher == null ||
        options.extra[skipAuthKey] == true ||
        options.extra[_retriedKey] == true) {
      return handler.next(err);
    }

    try {
      // Request này có thể đã mang token cũ trong lúc một request khác vừa
      // refresh xong. Khi đó token trong kho đã mới: gửi lại, đừng refresh nữa.
      final sent = options.headers['Authorization'];
      // Phiên đã bị từ chối cho chính token này: đừng refresh/đăng xuất thêm
      // lần nữa cho các request đến muộn.
      if (sent != null && sent == _rejectedAuth) return handler.next(err);
      final current = await _tokenStorage.readAccessToken();
      final alreadyRenewed =
          current != null && current.isNotEmpty && sent != 'Bearer $current';

      if (!alreadyRenewed) {
        final ok = await _refreshOnce(refresher);
        if (!ok) {
          _rejectedAuth = sent as String?;
          _onSessionExpired?.call();
          return handler.next(err);
        }
      }
      options.extra[_retriedKey] = true;
      return handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      return handler.next(e);
    } on Exception {
      // Refresh gặp sự cố tạm (mất mạng): trả lại lỗi 401 gốc, giữ phiên.
      return handler.next(err);
    }
  }

  /// Mọi request lỗi cùng lúc chờ chung một Future.
  Future<bool> _refreshOnce(SessionRefresher refresher) {
    final running = _refreshing;
    if (running != null) return running;
    final future = refresher().whenComplete(() => _refreshing = null);
    _refreshing = future;
    return future;
  }
}
