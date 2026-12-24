import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/reports/data/reports_repository.dart';
import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/domain/top_product.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reports_providers.g.dart';

@riverpod
ReportsRepository reportsRepository(Ref ref) =>
    ReportsRepository(ref.watch(apiClientProvider));

/// [date] được chuẩn hóa về ngày thuần để cùng một ngày luôn gọi API một lần.
@riverpod
Future<DailyProfit> dailyProfit(Ref ref, DateTime date) {
  final day = DateTime(date.year, date.month, date.day);
  return ref.watch(reportsRepositoryProvider).getDailyProfit(day);
}

/// [from] và [to] được chuẩn hóa về ngày thuần (cùng lý do như dailyProfit).
@riverpod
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
@riverpod
Future<List<CashflowDay>> cashflow(
  Ref ref, {
  required DateTime from,
  required DateTime to,
}) {
  final start = DateTime(from.year, from.month, from.day);
  final end = DateTime(to.year, to.month, to.day);
  return ref.watch(reportsRepositoryProvider).getCashflow(from: start, to: end);
}
