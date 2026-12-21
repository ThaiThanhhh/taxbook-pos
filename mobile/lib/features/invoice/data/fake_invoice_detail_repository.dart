import 'package:dt13_pos/features/invoice/domain/invoice.dart';
import 'package:dt13_pos/features/invoice/domain/invoice_detail.dart';

/// Fake chi tiết hóa đơn khi backend chưa xong.
final class FakeInvoiceDetailRepository implements InvoiceDetailRepository {
  FakeInvoiceDetailRepository({
    this.delay = const Duration(milliseconds: 300),
    this.onGet,
    this.onRetry,
    Map<String, InvoiceDetail>? seed,
  }) : _seed = Map.unmodifiable(seed ?? kMockDetails);

  final Duration delay;

  Future<InvoiceDetail?> Function(String id)? onGet;

  Future<InvoiceRetryResult> Function(String id)? onRetry;

  final Map<String, InvoiceDetail> _seed;

  final List<String> getCalls = [];
  final List<String> retryCalls = [];

  static final Map<String, InvoiceDetail> kMockDetails = {
    'inv-1': InvoiceDetail(
      id: 'inv-1',
      invoiceNumber: '0000001',
      series: '1C26-TDN',
      taxCode: 'TCT93B',
      invoiceStatus: InvoiceStatuses.issued,
      totalVnd: 105000,
      issuedAt: DateTime.utc(2026, 12, 10, 3, 34),
      orderId: 'order-1',
      sellerName: 'Quán Cơm Tấm 68',
      businessGroup: 'Ăn uống / F&B · Nhóm 2',
      lookupUrl: 'https://cqt.gdt.gov.vn/tra-cuu?m=TCT93B',
      items: const [
        InvoiceLineItem(name: 'Cơm sườn', quantity: 2, lineTotalVnd: 70000),
        InvoiceLineItem(name: 'Trà đá', quantity: 2, lineTotalVnd: 10000),
        InvoiceLineItem(name: 'Canh', quantity: 1, lineTotalVnd: 25000),
      ],
    ),
    'inv-3': InvoiceDetail(
      id: 'inv-3',
      invoiceNumber: null,
      series: null,
      taxCode: null,
      invoiceStatus: InvoiceStatuses.pending,
      totalVnd: 45000,
      issuedAt: DateTime.utc(2026, 12, 10, 8, 0),
      orderId: 'order-3',
      sellerName: 'Quán Cơm Tấm 68',
      businessGroup: 'Ăn uống / F&B · Nhóm 2',
      lookupUrl: null,
      items: const [
        InvoiceLineItem(name: 'Cơm gà', quantity: 1, lineTotalVnd: 45000),
      ],
    ),
    'inv-4': InvoiceDetail(
      id: 'inv-4',
      invoiceNumber: '00004',
      series: '1C26-TDN',
      taxCode: null,
      invoiceStatus: InvoiceStatuses.error,
      totalVnd: 120000,
      issuedAt: DateTime.utc(2026, 12, 9, 10, 20),
      orderId: 'order-4',
      sellerName: 'Quán Cơm Tấm 68',
      businessGroup: 'Ăn uống / F&B · Nhóm 2',
      lookupUrl: null,
      items: const [
        InvoiceLineItem(name: 'Cơm tấm đặc biệt', quantity: 2, lineTotalVnd: 120000),
      ],
    ),
  };

  @override
  Future<InvoiceDetail?> getById(String id) async {
    getCalls.add(id);
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final handler = onGet;
    if (handler != null) return handler(id);
    return _seed[id];
  }

  @override
  Future<InvoiceRetryResult> retry(String id) async {
    retryCalls.add(id);
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final handler = onRetry;
    if (handler != null) return handler(id);
    if (!_seed.containsKey(id)) {
      return const InvoiceRetryResult.fail(InvoiceRetryResult.notFound);
    }
    return const InvoiceRetryResult.ok();
  }
}
