import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/invoice/domain/invoice.dart';

/// GET `/invoices` qua [ApiClient] khi không dùng fake.
final class InvoiceRepositoryDio implements InvoiceRepository {
  const InvoiceRepositoryDio(this._client);

  final ApiClient _client;

  @override
  Future<InvoiceListPage> listInvoices({
    String? status,
    int page = 1,
    int perPage = 20,
  }) async {
    try {
      final response = await _client.get<Map<String, dynamic>>(
        '/invoices',
        queryParameters: {
          if (status != null && status.isNotEmpty) 'status': status,
          'page': page,
          'per_page': perPage,
        },
      );
      final body = response.data ?? const <String, dynamic>{};
      final raw = body['data'];
      final meta = body['meta'];
      final items = <Invoice>[];
      if (raw is List) {
        for (final row in raw) {
          if (row is Map<String, dynamic>) {
            items.add(_read(row));
          } else if (row is Map) {
            items.add(_read(Map<String, dynamic>.from(row)));
          }
        }
      }
      final total = meta is Map && meta['total'] is int
          ? meta['total'] as int
          : items.length;
      final pageNum = meta is Map && meta['page'] is int
          ? meta['page'] as int
          : page;
      return InvoiceListPage(data: items, total: total, page: pageNum);
    } on DioException catch (error) {
      throw StateError('Không tải được hóa đơn (${error.type.name}).');
    }
  }

  static Invoice _read(Map<String, dynamic> json) {
    final issuedRaw = json['issued_at'] ?? json['issuedAt'];
    final number =
        json['invoice_number'] as String? ??
        json['invoiceNumber'] as String? ??
        json['number'] as String?;
    return Invoice(
      id: '${json['id']}',
      invoiceNumber: json['issuance_mode'] == 'SANDBOX' && number != null
          ? 'MOCK-DEMO $number'
          : number,
      taxCode:
          json['tax_code'] as String? ??
          json['taxCode'] as String? ??
          json['provider_ref'] as String?,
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
    );
  }

  static String _mapStatus(String raw) {
    final s = raw.toLowerCase();
    return switch (s) {
      'issued' || 'sent' => InvoiceStatuses.issued,
      'error' || 'rejected' => InvoiceStatuses.error,
      'pending' || 'canceled' || 'cancelled' => InvoiceStatuses.pending,
      _ when InvoiceStatuses.all.contains(s) => s,
      _ => InvoiceStatuses.pending,
    };
  }
}
