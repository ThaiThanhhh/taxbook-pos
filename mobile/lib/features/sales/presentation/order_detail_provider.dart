import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/ports/order_detail_dao.dart';
import 'package:dt13_pos/core/ports/sync_trigger.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/sales/data/drift_order_detail_dao.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final orderDetailDaoProvider = Provider<OrderDetailDao>(
  (ref) => DriftOrderDetailDao(
    ref.watch(appDatabaseProvider),
    salesPattern: ref.watch(sandboxSalesPatternProvider),
  ),
);

final orderDetailProvider = StreamProvider.autoDispose
    .family<SavedOrderDetail?, String>(
      (ref, id) => ref.watch(orderDetailDaoProvider).watchDetail(id),
      retry: (_, _) => null,
    );

final queueOrderRetryProvider = Provider<Future<void> Function(String)>((ref) {
  final dao = ref.watch(orderDetailDaoProvider);
  final clock = ref.watch(clockProvider);
  final SyncTrigger trigger = ref.watch(syncRequestHubProvider);
  return (id) async {
    if (await dao.queueRetry(id, nowUtc: clock.nowUtc())) {
      // Chỉ báo có việc sau khi ghi local. Coordinator tự kiểm mạng và gửi.
      trigger.requestSync();
    }
  };
});
