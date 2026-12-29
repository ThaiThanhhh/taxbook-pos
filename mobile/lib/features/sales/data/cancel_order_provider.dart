import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/sales/data/cancel_order_repository_dio.dart';
import 'package:dt13_pos/features/sales/data/fake_cancel_order_repository.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Backend hủy đơn chưa xong → fake khi `useFakeSync`; thật khi tắt cờ.
final cancelOrderRepositoryProvider = Provider<CancelOrderRepository>((ref) {
  final env = ref.watch(appEnvProvider);
  if (sandboxSalesRequested) {
    final session = ref.watch(sandboxSalesSessionProvider);
    final network = ref.watch(networkStatusProvider);
    return CancelOrderRepositoryDio(
      ref.watch(apiClientProvider),
      queue: session?.queue,
      loginId: session?.loginId,
      isOnline: () => ref.mounted && session != null && network.isOnline,
    );
  }
  if (env.useFakeSync) return FakeCancelOrderRepository();
  return CancelOrderRepositoryDio(ref.watch(apiClientProvider));
});

final sandboxCancelEligibleProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, orderId) async {
      if (!sandboxSalesRequested ||
          ref.watch(networkOnlineProvider).value != true) {
        return false;
      }
      final repo = ref.watch(cancelOrderRepositoryProvider);
      return repo is CancelOrderRepositoryDio && await repo.canCancel(orderId);
    }, retry: (_, _) => null);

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

/// Ghi bản ghi hủy đơn vào DB local sau khi server xác nhận thành công.
/// Trả true nếu đã ghi, false nếu đơn không có trên máy hoặc đã hủy trước đó.
final markOrderCancelledProvider =
    Provider<
      Future<bool> Function({
        required String orderId,
        required CancelReason reason,
        String? note,
      })
    >((ref) {
      final db = ref.watch(appDatabaseProvider);
      final clock = ref.watch(clockProvider);
      return ({required String orderId, required CancelReason reason, String? note}) async {
        // Cùng định dạng ISO UTC chính xác tới mili-giây như worker.
        final now = DateTime.fromMillisecondsSinceEpoch(
          clock.nowUtc().millisecondsSinceEpoch,
          isUtc: true,
        ).toIso8601String();
        return db.markOrderCancelled(
          orderId: orderId,
          cancelReason: reason.apiValue,
          cancelNote: note,
          cancelledAt: now,
        );
      };
    });
