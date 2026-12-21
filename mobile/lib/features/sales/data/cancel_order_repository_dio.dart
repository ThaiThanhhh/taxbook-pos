import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';

/// POST `/sales/{id}/cancel` qua [ApiClient].
final class CancelOrderRepositoryDio implements CancelOrderRepository {
  const CancelOrderRepositoryDio(this._client);

  final ApiClient _client;

  @override
  Future<CancelOrderResult> cancel({
    required String orderId,
    required CancelReason reason,
    String? note,
  }) async {
    final trimmedNote = note?.trim();
    final body = <String, Object?>{
      'reason': reason.apiValue,
      if (trimmedNote != null && trimmedNote.isNotEmpty) 'note': trimmedNote,
    };
    try {
      final response = await _client.post<Object?>(
        '/sales/${Uri.encodeComponent(orderId)}/cancel',
        data: body,
      );
      final code = response.statusCode ?? 0;
      if (code >= 200 && code < 300) return const CancelOrderResult.ok();
      return _fromStatus(code);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status != null) return _fromStatus(status);
      return const CancelOrderResult.fail(CancelOrderResult.network);
    }
  }

  static CancelOrderResult _fromStatus(int code) {
    if (code == 404) {
      return const CancelOrderResult.fail(CancelOrderResult.notFound);
    }
    if (code == 409) {
      return const CancelOrderResult.fail(CancelOrderResult.periodLocked);
    }
    return CancelOrderResult.fail('http_$code');
  }
}
