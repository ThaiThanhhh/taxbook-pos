import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';

final class SyncRemoteDio implements SyncRemote {
  const SyncRemoteDio({required this._client, required this._env});

  final ApiClient _client;
  final AppEnv _env;

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async {
    final Response<String> response;
    try {
      response = await _client.post<String>(
        _env.ordersUrl.toString(),
        // SaveOrder đã ghi JSON hoàn chỉnh. Không bọc hoặc thêm trường ở đây.
        data: payload,
        options: Options(
          headers: {'Idempotency-Key': idempotencyKey},
          contentType: Headers.jsonContentType,
          // Tự parse để nhận ra cả phản hồi HTML được gắn nhãn JSON.
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null,
          followRedirects: false,
        ),
      );
    } on DioException catch (error) {
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          throw const SyncTransportException(SyncTransportFailure.timeout);
        case DioExceptionType.connectionError:
          throw const SyncTransportException(SyncTransportFailure.connection);
        default:
          if (error.error is SocketException) {
            throw const SyncTransportException(SyncTransportFailure.connection);
          }
          rethrow;
      }
    } on SocketException {
      throw const SyncTransportException(SyncTransportFailure.connection);
    }

    final status = response.statusCode!;
    final Object? decoded;
    try {
      decoded = jsonDecode(response.data ?? '');
    } on FormatException {
      return SyncAck.unparseable(status);
    }
    if (decoded is! Map<String, Object?>) return SyncAck.unparseable(status);

    final retryable = decoded['retryable'];
    return SyncAck(
      statusCode: status,
      retryable: retryable is bool ? retryable : null,
    );
  }
}
