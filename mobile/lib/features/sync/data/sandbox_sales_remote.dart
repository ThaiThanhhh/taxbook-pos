import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/auth_interceptor.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_queue.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';

typedef SalesReceipt = ({
  String status,
  String? saleId,
  String? reason,
  String? reviewId,
});

Map<String, SalesReceipt> parseSalesResults(
  Object? body,
  Set<String> expected,
) {
  if (body is! Map || body['results'] is! List) return {};
  final receipts = <String, SalesReceipt>{};
  final seen = <String>{};
  for (final result in body['results'] as List) {
    if (result is! Map) continue;
    final id = result['client_op_id'];
    if (id is! String || !expected.contains(id)) continue;
    if (!seen.add(id)) {
      receipts.remove(id);
      continue;
    }
    final status = result['status'];
    final saleId = result['sale_id'];
    if (const {'SYNCED', 'INVOICED', 'CANCELED', 'REFUNDED'}.contains(status) &&
        saleId is String &&
        saleId.isNotEmpty) {
      receipts[id] = (
        status: status as String,
        saleId: saleId,
        reason: null,
        reviewId: null,
      );
    } else if (status == 'PENDING_REVIEW') {
      final reason = result['reason'];
      final review = result['review_id'];
      if (reason is String &&
          reason.isNotEmpty &&
          review is String &&
          review.isNotEmpty) {
        receipts[id] = (
          status: status,
          saleId: null,
          reason: reason,
          reviewId: review,
        );
      }
    } else if (status == 'REJECTED') {
      final wrapped = result['error'];
      final error = wrapped is Map ? wrapped['error'] : null;
      final code = error is Map ? error['code'] : null;
      receipts[id] = (
        status: status,
        saleId: null,
        reason: code is String ? code : 'REJECTED',
        reviewId: null,
      );
    }
  }
  return receipts;
}

final class SandboxSalesRemote implements SyncRemote {
  SandboxSalesRemote(
    this.client,
    this.queue, {
    required this.loginId,
    this.verifySession,
    this.onStockRefresh,
    this.onAccepted,
  });

  final ApiClient client;
  final SandboxSalesQueue queue;
  final String loginId;
  final Future<bool> Function()? verifySession;
  final void Function(String productId)? onStockRefresh;
  final void Function()? onAccepted;

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async {
    queue.checkSession();
    final saved = jsonDecode(payload) as Map<String, dynamic>;
    final sales = saved['sales'];
    if (saved['sandbox_sales_scope'] != queue.scope ||
        sales is! List ||
        sales.length != 1 ||
        sales.single is! Map ||
        (sales.single as Map)['client_op_id'] != idempotencyKey) {
      return const SyncAck(
        statusCode: 422,
        retryable: false,
        errorCode: 'INVALID_SALES_ENVELOPE',
      );
    }
    final order = sales.single as Map;
    final ids = (order['items'] as List)
        .map((item) => item['product_id'] as String)
        .toSet();
    if (await queue.hasPendingDependencies(ids)) {
      return const SyncAck(
        statusCode: 503,
        retryable: true,
        errorCode: 'CATALOG_DEPENDENCY_PENDING',
      );
    }
    queue.checkSession();
    final Response<Object?> response;
    try {
      // Refresh checks the server-side session family, not just JWT expiry.
      if (await verifySession?.call() == false) {
        return const SyncAck(statusCode: 401, retryable: true);
      }
      queue.checkSession();
      response = await client.post<Object?>(
        '/sync/sales',
        data: {'device_id': saved['device_id'], 'sales': sales},
        options: Options(
          validateStatus: (status) => status != null && status != 401,
          followRedirects: false,
          extra: {
            AuthInterceptor.expectedLoginKey: loginId,
            AuthInterceptor.safeReplayKey: true,
          },
        ),
      );
    } on AuthFailure {
      // An offline or uncertain refresh must not discard a queued sale.
      return const SyncAck(statusCode: 503, retryable: true);
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        return const SyncAck(statusCode: 401, retryable: true);
      }
      final failure = switch (error.type) {
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.connectionTimeout => SyncTransportFailure.timeout,
        _ => SyncTransportFailure.connection,
      };
      throw SyncTransportException(failure);
    }
    queue.checkSession();
    final status = response.statusCode ?? 500;
    if (status != 200) {
      // Do not permanently discard an order due to an expired session.
      return SyncAck(
        statusCode: status,
        retryable: status == 401 ? true : null,
      );
    }
    final receipt = parseSalesResults(response.data, {
      idempotencyKey,
    })[idempotencyKey];
    if (receipt == null) return const SyncAck.unparseable(200);
    await queue.recordReceipt(
      idempotencyKey,
      status: receipt.status,
      saleId: receipt.saleId,
      reason: receipt.reason,
      reviewId: receipt.reviewId,
    );
    if (receipt.saleId == null) {
      return SyncAck(
        statusCode: 422,
        retryable: false,
        errorCode: receipt.status == 'PENDING_REVIEW'
            ? 'PENDING_REVIEW:${receipt.reason}'
            : receipt.reason,
      );
    }
    onAccepted?.call();
    for (final id in ids) {
      unawaited(_refreshStock(id));
    }
    return SyncAck(statusCode: 200, orderId: receipt.saleId);
  }

  Future<void> _refreshStock(String id) async {
    try {
      queue.checkSession();
      await client.get<Object?>(
        '/products/${Uri.encodeComponent(id)}/stock',
        options: Options(extra: {AuthInterceptor.expectedLoginKey: loginId}),
      );
      queue.checkSession();
      onStockRefresh?.call(id);
    } catch (_) {
      // A failed display refresh must never reclassify a committed order.
    }
  }
}
