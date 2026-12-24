import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/data/reports_repository.dart';
import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/presentation/cashflow_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final from = DateTime(2026, 12, 15);
  final to = DateTime(2026, 12, 21);

  Widget createWidgetUnderTest(Override override) {
    return ProviderScope(
      retry: (count, error) => null,
      overrides: [override],
      child: MaterialApp(
        home: CashflowScreen(
          initialRange: DateTimeRange(start: from, end: to),
        ),
      ),
    );
  }

  test('AppRoutes.cashflow được đăng ký và không công khai', () {
    expect(AppRoutes.cashflow, '/reports/cashflow');
    expect(AppRoutes.all, contains(AppRoutes.cashflow));
    expect(AppRoutes.isPublic(AppRoutes.cashflow), isFalse);
  });

  testWidgets('Hiển thị tổng quan dòng tiền dương và chi tiết từng ngày', (
    tester,
  ) async {
    const days = [
      CashflowDay(date: '2026-12-19', inflowVnd: 1000000, outflowVnd: 300000),
      CashflowDay(date: '2026-12-20', inflowVnd: 1500000, outflowVnd: 500000),
    ];

    await tester.pumpWidget(
      createWidgetUnderTest(
        cashflowProvider(from: from, to: to).overrideWith((ref) async => days),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Báo cáo dòng tiền'), findsOneWidget);
    expect(find.text('Từ 15/12/2026 đến 21/12/2026'), findsOneWidget);
    expect(find.text('Tổng quan dòng tiền'), findsOneWidget);
    expect(find.text('Dòng tiền dương'), findsOneWidget);
    expect(find.text('2.500.000 ₫'), findsOneWidget);
    expect(find.text('800.000 ₫'), findsOneWidget);
    expect(find.text('1.700.000 ₫'), findsOneWidget);
    expect(find.text('Chi tiết theo ngày (2 ngày)'), findsOneWidget);
    expect(find.text('20/12/2026'), findsOneWidget);
    expect(find.text('19/12/2026'), findsOneWidget);
  });

  testWidgets('Hiển thị nhãn Dòng tiền âm khi tiền ra vượt tiền vào', (
    tester,
  ) async {
    const days = [
      CashflowDay(date: '2026-12-20', inflowVnd: 400000, outflowVnd: 900000),
    ];

    await tester.pumpWidget(
      createWidgetUnderTest(
        cashflowProvider(from: from, to: to).overrideWith((ref) async => days),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dòng tiền âm'), findsOneWidget);
    expect(find.text('-500.000 ₫'), findsNWidgets(2));
  });

  testWidgets('Hiển thị EmptyState và khóa nút xuất khi chưa có giao dịch', (
    tester,
  ) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        cashflowProvider(
          from: from,
          to: to,
        ).overrideWith((ref) async => const <CashflowDay>[]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('Chưa có giao dịch dòng tiền'), findsOneWidget);

    final shareButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.ios_share),
    );
    expect(shareButton.onPressed, isNull);
    expect(shareButton.disabledColor, isNotNull);
  });

  testWidgets('Hiển thị thông báo rõ ràng khi máy chủ chưa mở API (404)', (
    tester,
  ) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        cashflowProvider(from: from, to: to).overrideWith(
          (ref) => Future<List<CashflowDay>>.error(
            const CashflowEndpointUnavailableException(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsOneWidget);
    expect(
      find.text('Báo cáo dòng tiền chưa sẵn sàng trên máy chủ.'),
      findsOneWidget,
    );
  });

  testWidgets('Hiển thị ErrorState khi lỗi mạng', (tester) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        cashflowProvider(from: from, to: to).overrideWith(
          (ref) => Future<List<CashflowDay>>.error(Exception('Lỗi mạng')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsOneWidget);
    expect(
      find.text('Không tải được báo cáo dòng tiền. Vui lòng thử lại.'),
      findsOneWidget,
    );
  });
}
