import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/invoice/data/sandbox_invoice_by_sale.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_list_provider.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final sandboxOrderInvoiceProvider = StreamProvider.autoDispose
    .family<SandboxInvoiceStatus?, String>((ref, orderId) async* {
      final session = ref.watch(sandboxSalesSessionProvider);
      if (session == null) {
        yield null;
        return;
      }
      final ApiClient client = ref.watch(apiClientProvider);
      final saleId = await session.queue.acceptedSaleId(orderId);
      if (saleId == null) {
        yield null;
        return;
      }
      final api = SandboxInvoiceBySale(client, loginId: session.loginId);
      var delay = const Duration(seconds: 2);
      while (ref.mounted) {
        session.queue.checkSession();
        final status = await api.read(saleId);
        session.queue.checkSession();
        if (!ref.mounted) return;
        if (status.status == 'ISSUED') ref.invalidate(invoiceListProvider);
        yield status;
        if (!status.waiting) return;
        await Future<void>.delayed(delay);
        if (delay.inSeconds < 16) delay *= 2;
      }
    }, retry: (_, _) => null);
