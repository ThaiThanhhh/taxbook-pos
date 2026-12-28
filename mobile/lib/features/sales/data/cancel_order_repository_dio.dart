import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/auth_interceptor.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_queue.dart';
import 'package:uuid/uuid.dart';

/// POST `/sales/{id}/cancel` qua [ApiClient].
final class CancelOrderRepositoryDio implements CancelOrderRepository {
  CancelOrderRepositoryDio(
    this._client, {
    this.queue,
    this.loginId,
    this.isOnline,
  }) : assert((queue == null) == (loginId == null));

  final ApiClient _client;
  final SandboxSalesQueue? queue;
  final String? loginId;
  final bool Function()? isOnline;
  final _inFlight = <String>{};

  Options get _options => Options(
    followRedirects: false,
    extra: {
      if (loginId != null) AuthInterceptor.expectedLoginKey: loginId,
    },
  );

  Future<bool> canCancel(String orderId) async {
    final current = queue;
    if (current == null || isOnline?.call() != true) return false;
    try {
      final saleId = await current.acceptedSaleId(orderId);
      if (saleId == null) return false;
      final id = Uri.encodeComponent(saleId);
      final sale = (await _client.get<Object?>('/sales/$id', options: _options)).data;
      if (sale is! Map || sale['id'] != saleId || sale['status'] != 'SYNCED') {
        return false;
      }
      current.checkSession();
      final invoice = (await _client.get<Object?>(
        '/invoices/by-sale/$id',
        options: _options,
      )).data;
      current.checkSession();
      return invoice is Map &&
          invoice['sale_id'] == saleId &&
          invoice.containsKey('invoice') &&
          invoice['invoice'] == null &&
          (invoice['issuance_status'] == 'NOT_REQUESTED' ||
              invoice['issuance_status'] == 'PENDING' && invoice['attempts'] == 0);
    } on DioException {
      return false;
    } on SalesDependencyMissing {
      return false;
    }
  }
  @override
  Future<CancelOrderResult> cancel({
    required String orderId,
    required CancelReason reason,
    String? note,
  }) async {
    if (isOnline?.call() == false) {
      return const CancelOrderResult.fail(CancelOrderResult.network);
    }
    if (!_inFlight.add(orderId)) {
      return const CancelOrderResult.fail(CancelOrderResult.inProgress);
    }
    try {
      final current = queue;
      final saleId = await current?.acceptedSaleId(orderId);
      if (current == null || saleId == null) {
        return const CancelOrderResult.fail(CancelOrderResult.notEligible);
      }
      final trimmedNote = note?.trim() ?? '';
      final description = trimmedNote.isEmpty
          ? reason.apiValue
          : '${reason.apiValue}: $trimmedNote';
      if (description.length > 500) {
        return const CancelOrderResult.fail(CancelOrderResult.invalidReason);
      }
      // Identify the exact intent, even after a dialog or app restart.
      // Do not include the login generation: reauth of the same scope may retry.
      final key = const Uuid().v5(
        Namespace.url.value,
        jsonEncode(['taxbook:fr-08', current.scope, saleId, description]),
      );
      current.checkSession();
      if (isOnline?.call() == false) {
        return const CancelOrderResult.fail(CancelOrderResult.network);
      }
      final options = _options;
      options.headers = {'Idempotency-Key': key};
      final response = await _client.post<Object?>(
        '/sales/${Uri.encodeComponent(saleId)}/cancel',
        data: {'reason': description},
        options: options,
      );
      current.checkSession();
      final data = response.data;
      if (response.statusCode == 200 && data is Map &&
          data['id'] == saleId && data['status'] == 'CANCELED') {
        return const CancelOrderResult.ok();
      }
      return const CancelOrderResult.fail(CancelOrderResult.unconfirmed);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status != null) return _fromResponse(status, error.response?.data);
      return const CancelOrderResult.fail(CancelOrderResult.network);
    } on SalesDependencyMissing {
      return const CancelOrderResult.fail(CancelOrderResult.notEligible);
    } finally {
      _inFlight.remove(orderId);
    }
  }

  static CancelOrderResult _fromResponse(int code, Object? body) {
    if (code == 404) {
      return const CancelOrderResult.fail(CancelOrderResult.notFound);
    }
    if (code == 409) {
      final error = body is Map ? body['error'] : null;
      final errorCode = error is Map ? error['code'] : null;
      final message = error is Map ? error['message'] : null;
      return CancelOrderResult.fail(switch ((errorCode, message)) {
        (CancelOrderResult.periodLocked, _) => CancelOrderResult.periodLocked,
        (_, 'Invoice already submitted or requires reconciliation') =>
          CancelOrderResult.invoiceConflict,
        (_, 'Sale already canceled or idempotency key reused with different input') =>
          CancelOrderResult.idempotencyConflict,
        (_, 'Sale is not in a cancellable state' || 'Sale already has a refund' ||
            'Sale already has a Ledger reversal') => CancelOrderResult.notEligible,
        _ => CancelOrderResult.conflict,
      });
    }
    return CancelOrderResult.fail('http_$code');
  }
}
