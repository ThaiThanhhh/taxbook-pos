import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/reports/data/reports_repository.dart';
import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/domain/top_product.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reports_providers.g.dart';

/// Không tự retry ngầm trên Riverpod 3.0 để lỗi 404/mạng hiện ngay trên UI
/// kèm nút "Thử lại", tránh bị giữ trạng thái loading.
Duration? _noRetry(int retryCount, Object error) => null;

/// The integration fixture books in Asia/Ho_Chi_Minh, not device local time.
DateTime reportClockNow() {
  final now = DateTime.now();
  return sandboxSalesRequested
      ? now.toUtc().add(const Duration(hours: 7))
      : now;
}

@riverpod
ReportsRepository reportsRepository(Ref ref) {
  if (sandboxSalesRequested) ref.watch(sandboxSalesSessionProvider);
  return ReportsRepository(ref.watch(apiClientProvider));
}

/// [date] được chuẩn hóa về ngày thuần để cùng một ngày luôn gọi API một lần.
@Riverpod(retry: _noRetry)
Future<DailyProfit> dailyProfit(Ref ref, DateTime date) {
  final day = DateTime(date.year, date.month, date.day);
  return ref.watch(reportsRepositoryProvider).getDailyProfit(day);
}

/// [from] và [to] được chuẩn hóa về ngày thuần (cùng lý do như dailyProfit).
@Riverpod(retry: _noRetry)
Future<List<TopProduct>> topProducts(
  Ref ref, {
  required DateTime from,
  required DateTime to,
  int limit = 10,
}) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day);
  return ref
      .watch(reportsRepositoryProvider)
      .getTopProducts(from: start, to: end, limit: limit);
}

/// [from] và [to] được chuẩn hóa về ngày thuần để tránh gọi lặp API cùng khoảng.
@Riverpod(retry: _noRetry)
Future<List<CashflowDay>> cashflow(
  Ref ref, {
  required DateTime from,
  required DateTime to,
}) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day);
  return ref.watch(reportsRepositoryProvider).getCashflow(from: start, to: end);
}
