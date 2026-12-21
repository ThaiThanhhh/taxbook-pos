import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/sales/data/cancel_order_repository_dio.dart';
import 'package:dt13_pos/features/sales/data/fake_cancel_order_repository.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Backend hủy đơn chưa xong → fake khi `useFakeSync`; thật khi tắt cờ.
final cancelOrderRepositoryProvider = Provider<CancelOrderRepository>((ref) {
  final env = ref.watch(appEnvProvider);
  if (env.useFakeSync) return FakeCancelOrderRepository();
  return CancelOrderRepositoryDio(ref.watch(apiClientProvider));
});

/// ID đơn đã hủy trên phiên này (DB local không UPDATE đơn đã ghi).
///
/// Chi tiết đơn ẩn nút "Hủy đơn" khi nằm trong tập này. Mất khi restart —
/// chờ sync/status từ server.
final locallyCancelledOrdersProvider =
    NotifierProvider<LocallyCancelledOrders, Set<String>>(
      LocallyCancelledOrders.new,
    );

final class LocallyCancelledOrders extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void mark(String orderId) {
    if (state.contains(orderId)) return;
    state = {...state, orderId};
  }

  bool contains(String orderId) => state.contains(orderId);
}
