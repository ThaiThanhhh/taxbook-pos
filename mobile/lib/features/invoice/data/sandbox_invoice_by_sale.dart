import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/auth_interceptor.dart';

final class SandboxInvoiceBySale {
  const SandboxInvoiceBySale(this.client, {required this.loginId});

  final ApiClient client;
  final String loginId;

  Future<SandboxInvoiceStatus> read(String saleId) async {
    final response = await client.get<Object?>(
      '/invoices/by-sale/${Uri.encodeComponent(saleId)}',
      options: Options(extra: {AuthInterceptor.expectedLoginKey: loginId}),
    );
    return SandboxInvoiceStatus.parse(response.data, saleId);
  }
}

final class SandboxInvoiceStatus {
  const SandboxInvoiceStatus(
    this.status, {
    this.invoiceId,
    this.code,
    this.totalVnd,
  });

  final String status;
  final String? invoiceId;
  final String? code;
  final int? totalVnd;

  bool get waiting => const {'PENDING', 'PROCESSING', 'RETRY'}.contains(status);

  static SandboxInvoiceStatus parse(Object? data, String saleId) {
    if (data is! Map ||
        data['sale_id'] != saleId ||
        data['issuance_status'] is! String) {
      throw const FormatException('Invalid invoice status response');
    }
    final status = data['issuance_status'] as String;
    final invoice = data['invoice'];
    if (status != 'ISSUED') return SandboxInvoiceStatus(status);
    if (invoice is! Map ||
        invoice['sale_id'] != saleId ||
        invoice['id'] is! String ||
        (invoice['id'] as String).isEmpty ||
        invoice['id'] != data['invoice_id'] ||
        invoice['series'] != 'MOCK-DEMO' ||
        invoice['issuance_mode'] != 'SANDBOX' ||
        invoice['status'] != 'ISSUED' ||
        invoice['number'] is! String ||
        invoice['total_vnd'] is! int) {
      throw const FormatException(
        'Sandbox invoice acknowledgement is incomplete',
      );
    }
    return SandboxInvoiceStatus(
      status,
      invoiceId: invoice['id'] as String,
      code: 'MOCK-DEMO ${invoice['number']}',
      totalVnd: invoice['total_vnd'] as int,
    );
  }
}
