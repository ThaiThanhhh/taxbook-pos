import 'package:dt13_pos/features/invoice/domain/invoice.dart';

/// Bản giả khi backend hóa đơn chưa xong. 6 hóa đơn mẫu, trễ 300ms.
final class FakeInvoiceRepository implements InvoiceRepository {
  FakeInvoiceRepository({
    this.delay = const Duration(milliseconds: 300),
    this.onList,
    List<Invoice>? seed,
  }) : _seed = List.unmodifiable(seed ?? kMockInvoices);

  final Duration delay;

  /// Null → lọc [_seed]. Gán trong test để ném lỗi / trả rỗng.
  Future<InvoiceListPage> Function({
    String? status,
    int page,
    int perPage,
  })?
  onList;

  final List<Invoice> _seed;

  int listCalls = 0;

  /// 6 hóa đơn: 2 pending, 2 issued, 2 error; 2 ngày khác nhau.
  static final List<Invoice> kMockInvoices = [
    Invoice(
      id: 'inv-1',
      invoiceNumber: '00001',
      taxCode: 'TCT93B',
      invoiceStatus: InvoiceStatuses.issued,
      totalVnd: 105000,
      issuedAt: DateTime.utc(2026, 12, 10, 3, 15),
      orderId: 'order-1',
    ),
    Invoice(
      id: 'inv-2',
      invoiceNumber: '00002',
      taxCode: 'TCT93B',
      invoiceStatus: InvoiceStatuses.issued,
      totalVnd: 89000,
      issuedAt: DateTime.utc(2026, 12, 10, 5, 40),
      orderId: 'order-2',
    ),
    Invoice(
      id: 'inv-3',
      invoiceNumber: null,
      taxCode: null,
      invoiceStatus: InvoiceStatuses.pending,
      totalVnd: 45000,
      issuedAt: DateTime.utc(2026, 12, 10, 8, 0),
      orderId: 'order-3',
    ),
    Invoice(
      id: 'inv-4',
      invoiceNumber: '00004',
      taxCode: null,
      invoiceStatus: InvoiceStatuses.error,
      totalVnd: 120000,
      issuedAt: DateTime.utc(2026, 12, 9, 10, 20),
      orderId: 'order-4',
    ),
    Invoice(
      id: 'inv-5',
      invoiceNumber: null,
      taxCode: null,
      invoiceStatus: InvoiceStatuses.pending,
      totalVnd: 67000,
      issuedAt: DateTime.utc(2026, 12, 9, 14, 5),
      orderId: 'order-5',
    ),
    Invoice(
      id: 'inv-6',
      invoiceNumber: '00006',
      taxCode: 'TCT88A',
      invoiceStatus: InvoiceStatuses.error,
      totalVnd: 33000,
      issuedAt: DateTime.utc(2026, 12, 9, 16, 45),
      orderId: 'order-6',
    ),
  ];

  @override
  Future<InvoiceListPage> listInvoices({
    String? status,
    int page = 1,
    int perPage = 20,
  }) async {
    listCalls++;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final handler = onList;
    if (handler != null) {
      return handler(status: status, page: page, perPage: perPage);
    }

    final filtered = status == null || status.isEmpty
        ? _seed
        : _seed.where((i) => i.invoiceStatus == status).toList(growable: false);

    // Mới nhất trước.
    final sorted = [...filtered]
      ..sort((a, b) => b.issuedAt.compareTo(a.issuedAt));

    final start = ((page - 1) * perPage).clamp(0, sorted.length);
    final end = (start + perPage).clamp(0, sorted.length);
    final slice = sorted.sublist(start, end);

    return InvoiceListPage(data: slice, total: sorted.length, page: page);
  }
}
