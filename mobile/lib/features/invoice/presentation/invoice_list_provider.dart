import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/invoice/data/fake_invoice_repository.dart';
import 'package:dt13_pos/features/invoice/data/invoice_repository_dio.dart';
import 'package:dt13_pos/features/invoice/domain/invoice.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Backend hóa đơn chưa xong → fake khi `useFakeSync`; Dio khi tắt cờ.
final invoiceRepositoryProvider = Provider<InvoiceRepository>((ref) {
  if (sandboxSalesRequested) ref.watch(sandboxSalesSessionProvider);
  final env = ref.watch(appEnvProvider);
  if (env.useFakeSync) return FakeInvoiceRepository();
  return InvoiceRepositoryDio(ref.watch(apiClientProvider));
});

/// Filter chip đang chọn trên màn danh sách.
final invoiceFilterProvider =
    NotifierProvider.autoDispose<InvoiceFilterController, InvoiceFilter>(
      InvoiceFilterController.new,
    );

final class InvoiceFilterController extends Notifier<InvoiceFilter> {
  @override
  InvoiceFilter build() => InvoiceFilter.all;

  void setStatus(String? status) {
    final next = InvoiceFilter(status: status);
    if (next != state) state = next;
  }
}

/// Danh sách hóa đơn theo [InvoiceFilter]; [InvoiceList.refresh] tải lại.
///
/// Riverpod 3.4: family AsyncNotifier nhận arg qua constructor, extends
/// [AsyncNotifier] (không còn FamilyAsyncNotifier riêng).
final invoiceListProvider = AsyncNotifierProvider.autoDispose
    .family<InvoiceList, List<Invoice>, InvoiceFilter>(InvoiceList.new);

final class InvoiceList extends AsyncNotifier<List<Invoice>> {
  InvoiceList(this.filter);

  final InvoiceFilter filter;

  @override
  Future<List<Invoice>> build() => _fetch(ref.watch(invoiceRepositoryProvider));

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => _fetch(ref.read(invoiceRepositoryProvider)),
    );
  }

  Future<List<Invoice>> _fetch(InvoiceRepository repository) async {
    final page = await repository.listInvoices(status: filter.status);
    return page.data;
  }
}
