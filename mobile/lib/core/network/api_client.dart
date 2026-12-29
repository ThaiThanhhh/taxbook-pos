import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_constants.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/auth_interceptor.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:flutter/foundation.dart';

/// Lớp mỏng bọc [Dio]. Repository của từng feature chỉ phụ thuộc vào
/// [ApiClient], không tự tạo Dio — để baseUrl, timeout, auth, log thống nhất.
class ApiClient {
  ApiClient({
    required AppEnv env,
    required TokenStorage tokenStorage,
    SessionRefresher? refresher,
    ScopedRefresher? scopedRefresher,
    void Function()? onSessionExpired,
    Dio? dio,
    void Function(String)? httpLog,
  }) : dio =
           dio ??
           Dio(
             BaseOptions(
               baseUrl: env.apiBaseUrl,
               connectTimeout: AppConstants.connectTimeout,
               receiveTimeout: AppConstants.receiveTimeout,
               sendTimeout: AppConstants.sendTimeout,
               contentType: Headers.jsonContentType,
               responseType: ResponseType.json,
             ),
           ) {
    this.dio.interceptors.add(
      AuthInterceptor(
        tokenStorage,
        dio: this.dio,
        refresher: refresher,
        scopedRefresher: scopedRefresher,
        onSessionExpired: onSessionExpired,
      ),
    );

    // Chỉ log metadata cố định. Không in URL, header, body hay DioException
    // thô: server có thể trả lại thông tin nhạy cảm trong body hoặc lỗi.
    if (kDebugMode && !env.isProd && env.enableHttpLog) {
      final log = httpLog ?? debugPrint;
      this.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            log('HTTP ${options.method}');
            handler.next(options);
          },
          onResponse: (response, handler) {
            log('HTTP status=${response.statusCode}');
            handler.next(response);
          },
          onError: (error, handler) {
            log('HTTP error=${error.type.name}');
            handler.next(error);
          },
        ),
      );
    }
  }

  final Dio dio;

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => dio.get<T>(path, queryParameters: queryParameters, options: options);

  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => dio.post<T>(
    path,
    data: data,
    queryParameters: queryParameters,
    options: options,
  );

  Future<Response<T>> put<T>(String path, {Object? data, Options? options}) =>
      dio.put<T>(path, data: data, options: options);

  Future<Response<T>> delete<T>(
    String path, {
    Object? data,
    Options? options,
  }) => dio.delete<T>(path, data: data, options: options);
}
