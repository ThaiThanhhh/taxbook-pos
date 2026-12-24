import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/sync/domain/bank_match_remote.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';

/// [BankMatchRemote] dùng Dio.
///
/// Đọc khoá `"op"` trong payload để chọn method:
/// - 'match'   → POST   [bankMatchUrl]
/// - 'unmatch' → DELETE [bankMatchUrl]/{id}  (khoá `"id"` trong payload)
///
/// Nếu [bankMatchUrl] null (BANK_MATCH_PATH chưa cấu hình) → ném lỗi ngay;
/// worker ghi `failed_permanent` và dừng gửi lại.
final class BankMatchRemoteDio implements BankMatchRemote {
  const BankMatchRemoteDio({required this._client, required this._env});

  final ApiClient _client;
  final AppEnv _env;

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async {
    final url = _env.bankMatchUrl;
    if (url == null) {
      // BANK_MATCH_PATH chưa cấu hình; không thể gửi — dừng vĩnh viễn.
      return const SyncAck(statusCode: 422, retryable: false);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      return const SyncAck.unparseable(0);
    }
    if (decoded is! Map<String, Object?>) {
      return const SyncAck.unparseable(0);
    }

    final op = BankMatchOp.tryParse(decoded['op'] as String?);
    if (op == null) {
      return const SyncAck(statusCode: 422, retryable: false);
    }

    final Response<String> response;
    try {
      final opts = Options(
        headers: {'Idempotency-Key': idempotencyKey},
        contentType: Headers.jsonContentType,
        responseType: ResponseType.plain,
        validateStatus: (s) => s != null,
        followRedirects: false,
      );
      response = switch (op) {
        BankMatchOp.match => await _client.post<String>(
          url.toString(),
          data: payload,
          options: opts,
        ),
        BankMatchOp.unmatch => await () {
          final id = (decoded as Map<String, Object?>)['id'] as String?;
          final target = id != null ? '$url/$id' : url.toString();
          return _client.delete<String>(target, options: opts);
        }(),
      };
    } on DioException catch (e) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          throw const SyncTransportException(SyncTransportFailure.timeout);
        case DioExceptionType.connectionError:
          throw const SyncTransportException(SyncTransportFailure.connection);
        default:
          if (e.error is SocketException) {
            throw const SyncTransportException(SyncTransportFailure.connection);
          }
          rethrow;
      }
    } on SocketException {
      throw const SyncTransportException(SyncTransportFailure.connection);
    }

    final status = response.statusCode!;
    final Object? body;
    try {
      body = jsonDecode(response.data ?? '');
    } on FormatException {
      return SyncAck.unparseable(status);
    }
    if (body is! Map<String, Object?>) return SyncAck.unparseable(status);
    final retryable = body['retryable'];
    return SyncAck(
      statusCode: status,
      retryable: retryable is bool ? retryable : null,
    );
  }
}
