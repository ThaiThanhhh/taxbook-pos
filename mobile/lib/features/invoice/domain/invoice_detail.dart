/// F22 / M-41 — chi tiết hóa đơn điện tử. Dart thuần.
library;

import 'package:dt13_pos/features/invoice/domain/invoice.dart';

/// Dòng hàng trên hóa đơn.
final class InvoiceLineItem {
  const InvoiceLineItem({
    required this.name,
    required this.quantity,
    required this.lineTotalVnd,
  });

  final String name;
  final int quantity;
  final int lineTotalVnd;
}

/// Chi tiết đầy đủ GET /invoices/{id}.
final class InvoiceDetail {
  const InvoiceDetail({
    required this.id,
    required this.invoiceStatus,
    required this.totalVnd,
    required this.issuedAt,
    required this.orderId,
    required this.items,
    this.invoiceNumber,
    this.series,
    this.taxCode,
    this.sellerName,
    this.businessGroup,
    this.lookupUrl,
    this.issuanceMode,
  });

  final String id;
  final String? invoiceNumber;

  /// Ký hiệu hóa đơn, ví dụ `1C26-TDN`.
  final String? series;
  final String? taxCode;

  /// `pending` | `issued` | `error`.
  final String invoiceStatus;
  final int totalVnd;
  final DateTime issuedAt;
  final String orderId;
  final String? sellerName;
  final String? businessGroup;
  final String? issuanceMode;

  bool get isSandbox => issuanceMode == 'SANDBOX';

  /// URL https tra cứu CQT. Null → ẩn card QR.
  final String? lookupUrl;
  final List<InvoiceLineItem> items;

  bool get hasLookupUrl {
    final url = lookupUrl;
    return url != null && url.startsWith('https://');
  }

  Invoice toListItem() => Invoice(
    id: id,
    invoiceNumber: invoiceNumber,
    taxCode: taxCode,
    invoiceStatus: invoiceStatus,
    totalVnd: totalVnd,
    issuedAt: issuedAt,
    orderId: orderId,
  );
}

/// Kết quả POST /invoices/{id}/retry.
final class InvoiceRetryResult {
  const InvoiceRetryResult._({required this.success, this.errorCode});

  const InvoiceRetryResult.ok() : this._(success: true);

  const InvoiceRetryResult.fail(String code)
    : this._(success: false, errorCode: code);

  final bool success;
  final String? errorCode;

  static const String periodLocked = 'PERIOD_LOCKED';
  static const String notFound = 'not_found';
  static const String network = 'network';
}

/// Hợp đồng chi tiết + gửi lại hóa đơn.
abstract interface class InvoiceDetailRepository {
  /// GET /invoices/{id}. Null nếu không tồn tại.
  Future<InvoiceDetail?> getById(String id);

  /// POST /invoices/{id}/retry.
  Future<InvoiceRetryResult> retry(String id);
}
