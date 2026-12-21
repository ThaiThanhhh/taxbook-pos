import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/invoice/data/fake_invoice_repository.dart';
import 'package:dt13_pos/features/invoice/domain/invoice.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_list_provider.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<GoRouter> _pump(
  WidgetTester tester, {
  required FakeInvoiceRepository repo,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: AppRoutes.invoices,
    routes: [
      GoRoute(
        path: AppRoutes.invoices,
        builder: (_, _) => const InvoiceListScreen(),
      ),
      GoRoute(
        path: AppRoutes.invoiceDetail,
        builder: (_, state) => Scaffold(
          body: Text('invoice:${state.pathParameters['id']}'),
        ),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [invoiceRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  return router;
}

void main() {
  testWidgets('f21_shows_loading_then_list', (tester) async {
    final gate = Completer<void>();
    final repo = FakeInvoiceRepository(
      delay: Duration.zero,
      onList: ({status, page = 1, perPage = 20}) async {
        await gate.future;
        return InvoiceListPage(
          data: FakeInvoiceRepository.kMockInvoices,
          total: FakeInvoiceRepository.kMockInvoices.length,
          page: 1,
        );
      },
    );

    await _pump(tester, repo: repo);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Số 00001'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Số 00001'), findsOneWidget);
    expect(find.text('Số 00002'), findsOneWidget);
    expect(find.textContaining('Chưa có số'), findsWidgets);
  });

  testWidgets('f21_filter_chip_pending_shows_only_pending', (tester) async {
    final repo = FakeInvoiceRepository(delay: Duration.zero);
    await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('filter-pending')));
    await tester.pumpAndSettle();

    // 2 pending trong mock — không còn row issued/error.
    expect(find.byKey(const ValueKey('inv-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('inv-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('inv-1')), findsNothing);
    expect(find.byKey(const ValueKey('inv-2')), findsNothing);
    expect(find.byKey(const ValueKey('inv-4')), findsNothing);
    expect(find.byKey(const ValueKey('inv-6')), findsNothing);

    // Chip trạng thái trên row chỉ còn "Chờ phát hành".
    expect(find.byKey(const ValueKey('status-chip-inv-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('status-chip-inv-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('status-chip-inv-1')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('status-chip-inv-3')),
        matching: find.text('Chờ phát hành'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('f21_empty_state_on_no_results', (tester) async {
    final repo = FakeInvoiceRepository(
      delay: Duration.zero,
      seed: const [],
    );
    await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text(InvoiceListScreen.emptyTitle), findsOneWidget);

    // Filter issued trên seed rỗng vẫn empty.
    await tester.tap(find.byKey(const ValueKey('filter-issued')));
    await tester.pumpAndSettle();
    expect(find.byType(EmptyState), findsOneWidget);
  });

  testWidgets('f21_error_state_with_retry', (tester) async {
    var shouldFail = true;
    final repo = FakeInvoiceRepository(
      delay: Duration.zero,
      onList: ({status, page = 1, perPage = 20}) async {
        if (shouldFail) throw StateError('boom');
        return InvoiceListPage(
          data: [FakeInvoiceRepository.kMockInvoices.first],
          total: 1,
          page: 1,
        );
      },
    );

    await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.text(InvoiceListScreen.errorMessage), findsOneWidget);
    expect(repo.listCalls, 1);

    shouldFail = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsNothing);
    expect(find.text('Số 00001'), findsOneWidget);
    expect(repo.listCalls, greaterThanOrEqualTo(2));
  });

  testWidgets('f21_tap_row_navigates_to_detail', (tester) async {
    final repo = FakeInvoiceRepository(delay: Duration.zero);
    final router = await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('inv-1')));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, AppRoutes.invoiceDetailLocation('inv-1'));
    expect(find.text('invoice:inv-1'), findsOneWidget);
  });

  testWidgets('f21_chip_issued_color_is_successLight', (tester) async {
    final repo = FakeInvoiceRepository(delay: Duration.zero);
    await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    // Chip trạng thái "Đã phát hành" trên row inv-1.
    final chip = tester.widget<Container>(
      find.byKey(const ValueKey('status-chip-inv-1')),
    );
    final deco = chip.decoration! as BoxDecoration;
    expect(deco.color, AppColors.successLight);

    final label = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('status-chip-inv-1')),
        matching: find.text('Đã phát hành'),
      ),
    );
    expect(label.style?.color, AppColors.success);
  });
}
