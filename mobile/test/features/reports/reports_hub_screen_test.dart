import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/ledger/presentation/manual_expense_screen.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/presentation/reports_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
    'Hiển thị tổng quan hôm nay, mục Báo cáo & Kê khai với Nhập chi phí tay và quay lại đúng trang Báo cáo',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      const todayProfit = DailyProfit(
        date: '2026-12-07',
        revenueVnd: 2500000,
        expenseVnd: 800000,
        profitVnd: 1700000,
      );

      final router = GoRouter(
        initialLocation: AppRoutes.reports,
        routes: [
          GoRoute(
            path: AppRoutes.reports,
            builder: (_, _) => const ReportsHubScreen(showBottomNav: false),
          ),
          GoRoute(
            path: AppRoutes.manualExpense,
            builder: (_, _) => const ManualExpenseScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dailyProfitProvider(today).overrideWith((ref) async => todayProfit),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
      expect(find.textContaining('Tổng quan hôm nay'), findsOneWidget);
      expect(find.text('1.700.000 ₫'), findsOneWidget);
      expect(find.text('Báo cáo & Kê khai'), findsOneWidget);
      expect(find.text('Nhập chi phí tay'), findsOneWidget);

      expect(find.text('Báo cáo lãi / lỗ theo ngày'), findsNothing);
      expect(find.text('Sản phẩm bán chạy'), findsNothing);
      expect(find.text('Ước tính thuế HKD'), findsNothing);
      expect(find.text('Tờ khai nháp & Chốt kỳ'), findsNothing);

      await tester.tap(find.text('Nhập chi phí tay'));
      await tester.pumpAndSettle();

      expect(find.text('Thông tin khoản chi'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
    },
  );
}
