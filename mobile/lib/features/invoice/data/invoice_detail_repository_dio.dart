import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/invoice/domain/invoice.dart';
import 'package:dt13_pos/features/invoice/domain/invoice_detail.dart';

/// GET/POST `/invoices/{id}` qua [ApiClient].
final class InvoiceDetailRepositoryDio implements InvoiceDetailRepository {
  const InvoiceDetailRepositoryDio(this._client);

  final ApiClient _client;

  @override
  Future<InvoiceDetail?> getById(String id) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/invoices/${Uri.encodeComponent(id)}',
      );
      final data = response.data;
      if (data == null) return null;
      return _read(data);
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return null;
      throw StateError('Không tải được hóa đơn (${error.type.name}).');
    }
  }

  @override
  Future<InvoiceRetryResult> retry(String id) async {
    try {
      final response = await _client.post<Object?>(
        '/invoices/${Uri.encodeComponent(id)}/retry',
      );
      final code = response.statusCode ?? 0;
      if (code >= 200 && code < 300) return const InvoiceRetryResult.ok();
      return _fromStatus(code);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status != null) return _fromStatus(status);
      return const InvoiceRetryResult.fail(InvoiceRetryResult.network);
    }
  }

  static InvoiceRetryResult _fromStatus(int code) {
    if (code == 404) {
      return const InvoiceRetryResult.fail(InvoiceRetryResult.notFound);
    }
    if (code == 409) {
      return const InvoiceRetryResult.fail(InvoiceRetryResult.periodLocked);
    }
    return InvoiceRetryResult.fail('http_$code');
  }

  static InvoiceDetail _read(Map<String, dynamic> json) {
    final itemsRaw = json['items'] ?? json['order_items'] ?? json['orderItems'];
    final items = <InvoiceLineItem>[];
    if (itemsRaw is List) {
      for (final row in itemsRaw) {
        if (row is! Map) continue;
        final m = Map<String, dynamic>.from(row);
        items.add(
          InvoiceLineItem(
            name: '${m['name'] ?? m['name_snapshot'] ?? ''}',
            quantity: (m['quantity'] as num?)?.toInt() ?? 0,
            lineTotalVnd:
                (m['line_total_vnd'] as num?)?.toInt() ??
                (m['lineTotalVnd'] as num?)?.toInt() ??
                0,
          ),
        );
      }
    }
    final issuedRaw = json['issued_at'] ?? json['issuedAt'];
    return InvoiceDetail(
      id: '${json['id']}',
      invoiceNumber:
          json['invoice_number'] as String? ??
          json['invoiceNumber'] as String? ??
          json['number'] as String?,
      series: json['series'] as String? ?? json['ky_hieu'] as String?,
      taxCode:
          json['tax_code'] as String? ??
          json['taxCode'] as String?,
      issuanceMode: json['issuance_mode'] as String?,
      invoiceStatus: _mapStatus(
        '${json['invoice_status'] ?? json['invoiceStatus'] ?? json['status'] ?? ''}',
      ),
      totalVnd:
          (json['total_vnd'] as num?)?.toInt() ??
          (json['totalVnd'] as num?)?.toInt() ??
          0,
      issuedAt: issuedRaw is String
          ? DateTime.parse(issuedRaw).toUtc()
          : DateTime.now().toUtc(),
      orderId:
          '${json['order_id'] ?? json['orderId'] ?? json['sale_id'] ?? ''}',
      sellerName:
          json['seller_name'] as String? ?? json['sellerName'] as String?,
      businessGroup:
          json['business_group'] as String? ??
          json['businessGroup'] as String?,
      lookupUrl:
          json['lookup_url'] as String? ?? json['lookupUrl'] as String?,
      items: items,
    );
  }

  static String _mapStatus(String raw) {
    final s = raw.toLowerCase();
    return switch (s) {
      'issued' || 'sent' => InvoiceStatuses.issued,
      'error' || 'rejected' => InvoiceStatuses.error,
      _ when InvoiceStatuses.all.contains(s) => s,
      _ => InvoiceStatuses.pending,
    };
  }
}
