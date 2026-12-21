/// F21 / M-40 — danh sách hóa đơn điện tử. Dart thuần.
library;

/// Trạng thái hóa đơn trên UI (map API mock).
abstract final class InvoiceStatuses {
  static const String pending = 'pending';
  static const String issued = 'issued';
  static const String error = 'error';

  static const Set<String> all = {pending, issued, error};
}

/// Bộ lọc danh sách. [status] null = Tất cả.
final class InvoiceFilter {
  const InvoiceFilter({this.status});

  /// `pending` | `issued` | `error` | null (tất cả).
  final String? status;

  static const InvoiceFilter all = InvoiceFilter();

  @override
  bool operator ==(Object other) =>
      other is InvoiceFilter && other.status == status;

  @override
  int get hashCode => status.hashCode;
}

/// Một hóa đơn trong danh sách.
final class Invoice {
  const Invoice({
    required this.id,
    required this.invoiceStatus,
    required this.totalVnd,
    required this.issuedAt,
    required this.orderId,
    this.invoiceNumber,
    this.taxCode,
  });

  final String id;

  /// Số hóa đơn hiển thị, ví dụ `00001`. Null khi chưa cấp.
  final String? invoiceNumber;

  /// Mã CQT, ví dụ `TCT93B`. Null khi chưa có.
  final String? taxCode;

  /// `pending` | `issued` | `error`.
  final String invoiceStatus;

  final int totalVnd;

  /// Thời điểm phát hành / tạo (UTC).
  final DateTime issuedAt;

  final String orderId;

  String get numberLabel =>
      invoiceNumber == null || invoiceNumber!.isEmpty
      ? 'Chưa có số'
      : 'Số $invoiceNumber';

  String get taxCodeLabel =>
      taxCode == null || taxCode!.isEmpty ? '—' : taxCode!;
}

/// Trang kết quả GET /invoices.
final class InvoiceListPage {
  const InvoiceListPage({
    required this.data,
    required this.total,
    required this.page,
  });

  final List<Invoice> data;
  final int total;
  final int page;
}

/// Hợp đồng đọc danh sách hóa đơn.
abstract interface class InvoiceRepository {
  /// GET /invoices?status=&page=&per_page=
  Future<InvoiceListPage> listInvoices({
    String? status,
    int page = 1,
    int perPage = 20,
  });
}
