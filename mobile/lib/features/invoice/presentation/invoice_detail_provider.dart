import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/invoice/data/fake_invoice_detail_repository.dart';
import 'package:dt13_pos/features/invoice/data/invoice_detail_repository_dio.dart';
import 'package:dt13_pos/features/invoice/domain/invoice_detail.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final invoiceDetailRepositoryProvider = Provider<InvoiceDetailRepository>((
  ref,
) {
  final env = ref.watch(appEnvProvider);
  if (env.useFakeSync) return FakeInvoiceDetailRepository();
  return InvoiceDetailRepositoryDio(ref.watch(apiClientProvider));
});

/// Chi tiết một hóa đơn theo id; [InvoiceDetailNotifier.refresh] tải lại.
final invoiceDetailProvider = AsyncNotifierProvider.autoDispose
    .family<InvoiceDetailNotifier, InvoiceDetail?, String>(
      InvoiceDetailNotifier.new,
    );

final class InvoiceDetailNotifier extends AsyncNotifier<InvoiceDetail?> {
  InvoiceDetailNotifier(this.invoiceId);

  final String invoiceId;

  @override
  Future<InvoiceDetail?> build() => _fetch();

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(_fetch);
  }

  Future<InvoiceDetail?> _fetch() =>
      ref.read(invoiceDetailRepositoryProvider).getById(invoiceId);
}
