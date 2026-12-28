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
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
    expect(find.text('-500.000 ₫'), findsOneWidget);
    expect(find.text('Ngày 20/12/2026'), findsOneWidget);
    expect(find.text('Chi tiết theo ngày (1 ngày)'), findsNothing);
  });

  testWidgets('Hiển thị nhãn Dòng tiền cân bằng khi tiền vào bằng tiền ra', (
    tester,
  ) async {
    const days = [
      CashflowDay(date: '2026-12-20', inflowVnd: 500000, outflowVnd: 500000),
    ];

    await tester.pumpWidget(
      createWidgetUnderTest(
        cashflowProvider(from: from, to: to).overrideWith((ref) async => days),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dòng tiền cân bằng'), findsOneWidget);
    expect(find.text('Dòng tiền dương'), findsNothing);
    expect(find.text('Dòng tiền âm'), findsNothing);
  });

  testWidgets(
    'Giữ đầy đủ dòng 0/0 khi API đã trả trên cả giao diện và nút xuất trên AppBar',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const days = [
        CashflowDay(date: '2026-12-18', inflowVnd: 0, outflowVnd: 0),
        CashflowDay(date: '2026-12-20', inflowVnd: 1000, outflowVnd: 200),
      ];

      await tester.pumpWidget(
        createWidgetUnderTest(
          cashflowProvider(
            from: from,
            to: to,
          ).overrideWith((ref) async => days),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chi tiết theo ngày (2 ngày)'), findsOneWidget);
      expect(find.text('20/12/2026'), findsOneWidget);
      expect(find.text('18/12/2026'), findsOneWidget);

      await tester.tap(find.widgetWithIcon(IconButton, Icons.ios_share));
      await tester.pumpAndSettle();

      expect(find.textContaining('20/12/2026'), findsWidgets);
      expect(find.textContaining('18/12/2026'), findsWidgets);
    },
  );

  testWidgets(
    'Khi API chỉ trả ngày 0/0 vẫn giữ hiển thị với nhãn cân bằng và tỷ lệ 0%',
    (tester) async {
      await tester.pumpWidget(
        createWidgetUnderTest(
          cashflowProvider(from: from, to: to).overrideWith(
            (ref) async => const [
              CashflowDay(date: '2026-12-20', inflowVnd: 0, outflowVnd: 0),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(EmptyState), findsNothing);
      expect(find.text('Dòng tiền cân bằng'), findsOneWidget);
      expect(find.text('Vào: 0%'), findsOneWidget);
      expect(find.text('Ra: 0%'), findsOneWidget);
      expect(find.text('Ngày 20/12/2026'), findsOneWidget);
      expect(find.text('Chi tiết theo ngày (1 ngày)'), findsNothing);

      final shareButton = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.ios_share),
      );
      expect(shareButton.onPressed, isNotNull);
    },
  );

  testWidgets('Hiển thị EmptyState và khóa nút xuất khi API trả mảng rỗng', (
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

  testWidgets(
    'Hiển thị ngay thông báo lỗi 404 mà không bị giữ trạng thái loading',
    (tester) async {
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

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ErrorState), findsOneWidget);
      expect(
        find.text('Báo cáo dòng tiền chưa sẵn sàng trên máy chủ.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Hiển thị ErrorState ngay khi lỗi mạng', (tester) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        cashflowProvider(from: from, to: to).overrideWith(
          (ref) => Future<List<CashflowDay>>.error(Exception('Lỗi mạng')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(ErrorState), findsOneWidget);
    expect(
      find.text('Không tải được báo cáo dòng tiền. Vui lòng thử lại.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Hiển thị phân bổ Tiền mặt, Chuyển khoản và Khác khi có dữ liệu',
    (tester) async {
      tester.view.physicalSize = const Size(360, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const days = [
        CashflowDay(
          date: '2026-12-20',
          inflowVnd: 1500000000,
          outflowVnd: 156000000,
          cashInflowVnd: 600000000,
          cashOutflowVnd: 6000000,
          bankInflowVnd: 900000000,
          bankOutflowVnd: 150000000,
          otherInflowVnd: 100000,
          otherOutflowVnd: 0,
        ),
      ];

      await tester.pumpWidget(
        createWidgetUnderTest(
          cashflowProvider(
            from: from,
            to: to,
          ).overrideWith((ref) async => days),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Phân bổ theo kênh thanh toán'), findsOneWidget);
      expect(find.text('Tiền mặt'), findsWidgets);
      expect(find.text('Chuyển khoản'), findsWidgets);
      expect(find.text('Khác / Thẻ'), findsWidgets);
      expect(find.text('Vào: +900.000.000 ₫'), findsWidgets);
      expect(find.text('Ra: -150.000.000 ₫'), findsWidgets);
    },
  );
}
