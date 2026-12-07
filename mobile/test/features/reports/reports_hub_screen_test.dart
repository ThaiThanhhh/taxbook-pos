import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/presentation/reports_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Hiển thị tổng quan hôm nay và 4 lối tắt báo cáo/sổ sách', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    const todayProfit = DailyProfit(
      date: '2026-12-07',
      revenueVnd: 2500000,
      expenseVnd: 800000,
      profitVnd: 1700000,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dailyProfitProvider(today).overrideWith((ref) async => todayProfit),
        ],
        child: const MaterialApp(home: ReportsHubScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
    expect(find.textContaining('Tổng quan hôm nay'), findsOneWidget);
    expect(find.text('1.700.000 ₫'), findsOneWidget);
    expect(find.text('Báo cáo lãi / lỗ theo ngày'), findsOneWidget);
    expect(find.text('Sản phẩm bán chạy'), findsOneWidget);
  });
}
