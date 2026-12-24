import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/presentation/cashflow_screen.dart';
import 'package:dt13_pos/features/reports/presentation/reports_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
    'Hiển thị trực tiếp Báo cáo ngày, thẻ Báo cáo dòng tiền (M-61) và quay lại đúng trang Báo cáo',
    (tester) async {
      final today = DateTime(2026, 12, 7);
      const todayProfit = DailyProfit(
        date: '2026-12-07',
        revenueVnd: 2500000,
        expenseVnd: 800000,
        profitVnd: 1700000,
      );
      final cashflowRange = DateTimeRange(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 7),
      );

      final router = GoRouter(
        initialLocation: AppRoutes.reports,
        routes: [
          GoRoute(
            path: AppRoutes.reports,
            builder: (_, _) =>
                ReportsHubScreen(showBottomNav: false, initialDate: today),
          ),
          GoRoute(
            path: AppRoutes.cashflow,
            builder: (_, _) => CashflowScreen(initialRange: cashflowRange),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dailyProfitProvider(today).overrideWith((ref) async => todayProfit),
            cashflowProvider(
              from: cashflowRange.start,
              to: cashflowRange.end,
            ).overrideWith(
              (ref) async => const [
                CashflowDay(
                  date: '2026-12-07',
                  inflowVnd: 2500000,
                  outflowVnd: 800000,
                ),
              ],
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
      expect(find.text('Báo cáo dòng tiền'), findsOneWidget);
      expect(find.text('Báo cáo ngày'), findsOneWidget);
      expect(find.text('Ngày: 07/12/2026'), findsOneWidget);
      expect(find.text('Tổng doanh thu'), findsOneWidget);
      expect(find.text('1.700.000 ₫'), findsOneWidget);

      expect(find.textContaining('Tổng quan hôm nay'), findsNothing);
      expect(find.text('Nhập chi phí tay'), findsNothing);
      expect(find.text('Sản phẩm bán chạy'), findsNothing);

      await tester.tap(find.text('Báo cáo dòng tiền'));
      await tester.pumpAndSettle();

      expect(find.text('Tổng quan dòng tiền'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
    },
  );
}
