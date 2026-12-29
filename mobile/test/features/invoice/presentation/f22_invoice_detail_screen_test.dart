import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/invoice/data/fake_invoice_detail_repository.dart';
import 'package:dt13_pos/features/invoice/domain/invoice.dart';
import 'package:dt13_pos/features/invoice/domain/invoice_detail.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_detail_provider.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

InvoiceDetail _detail({
  required String id,
  required String status,
  String? lookupUrl,
  String? issuanceMode,
  String? taxCode = 'TCT93B',
}) => InvoiceDetail(
  id: id,
  invoiceNumber: '0000001',
  series: '1C26-TDN',
  taxCode: taxCode,
  invoiceStatus: status,
  totalVnd: 105000,
  issuedAt: DateTime.utc(2026, 12, 10, 3, 34),
  orderId: 'order-1',
  sellerName: 'Quán Cơm Tấm 68',
  businessGroup: 'Ăn uống / F&B · Nhóm 2',
  lookupUrl: lookupUrl,
  issuanceMode: issuanceMode,
  items: const [
    InvoiceLineItem(name: 'Cơm sườn', quantity: 2, lineTotalVnd: 70000),
    InvoiceLineItem(name: 'Trà đá', quantity: 1, lineTotalVnd: 35000),
  ],
);

Future<void> _pump(
  WidgetTester tester, {
  required FakeInvoiceDetailRepository repo,
  String id = 'inv-1',
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: AppRoutes.invoiceDetailLocation(id),
    routes: [
      GoRoute(
        path: AppRoutes.invoices,
        builder: (_, _) => const Scaffold(body: Text('list')),
      ),
      GoRoute(
        path: AppRoutes.invoiceDetail,
        builder: (_, state) => InvoiceDetailScreen(
          key: ValueKey(state.pathParameters['id']),
          invoiceId: state.pathParameters['id']!,
        ),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [invoiceDetailRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
}

void main() {
  testWidgets('sandbox detail marks mock and does not offer legal export', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-1': _detail(
          id: 'inv-1',
          status: InvoiceStatuses.issued,
          issuanceMode: 'SANDBOX',
          lookupUrl: 'https://example.invalid/invoice',
        ),
      },
    );
    await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    expect(find.textContaining('không có giá trị pháp lý'), findsOneWidget);
    expect(find.byKey(const ValueKey('open-lookup')), findsNothing);
    expect(find.byKey(const ValueKey('invoice-pdf')), findsNothing);
    expect(find.byKey(const ValueKey('invoice-share')), findsNothing);
  });

  testWidgets('f22_issued_shows_success_banner', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-1': _detail(
          id: 'inv-1',
          status: InvoiceStatuses.issued,
          lookupUrl: 'https://cqt.gdt.gov.vn/x',
        ),
      },
    );
    await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('status-banner-issued')), findsOneWidget);
    expect(find.text('Hóa đơn đã phát hành'), findsOneWidget);
    expect(find.byKey(const ValueKey('invoice-retry')), findsNothing);
    expect(find.text(InvoiceDetailScreen.retryLabel), findsNothing);

    final banner = tester.widget<Container>(
      find.byKey(const ValueKey('status-banner-issued')),
    );
    expect(
      (banner.decoration as BoxDecoration?)?.color,
      AppColors.successLight,
    );
  });

  testWidgets('f22_error_shows_retry_button', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-4': _detail(id: 'inv-4', status: InvoiceStatuses.error),
      },
    );
    await _pump(tester, repo: repo, id: 'inv-4');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('status-banner-error')), findsOneWidget);
    expect(find.text('Hóa đơn gửi lỗi'), findsOneWidget);
    expect(find.byKey(const ValueKey('invoice-retry')), findsOneWidget);
    expect(find.text(InvoiceDetailScreen.retryLabel), findsOneWidget);

    final retry = tester.widget<FilledButton>(
      find.byKey(const ValueKey('invoice-retry')),
    );
    expect(retry.style?.backgroundColor?.resolve({}), AppColors.actionOrange);
  });

  testWidgets('f22_pending_shows_warning_banner', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-3': _detail(id: 'inv-3', status: InvoiceStatuses.pending),
      },
    );
    await _pump(tester, repo: repo, id: 'inv-3');
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('status-banner-pending')), findsOneWidget);
    expect(find.text('Hóa đơn chờ phát hành'), findsOneWidget);
    expect(find.byKey(const ValueKey('invoice-retry')), findsNothing);

    final banner = tester.widget<Container>(
      find.byKey(const ValueKey('status-banner-pending')),
    );
    expect(
      (banner.decoration as BoxDecoration?)?.color,
      AppColors.warningLight,
    );
  });

  testWidgets('f22_qr_hidden_when_no_lookup_url', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-3': _detail(
          id: 'inv-3',
          status: InvoiceStatuses.pending,
          lookupUrl: null,
        ),
      },
    );
    await _pump(tester, repo: repo, id: 'inv-3');
    await tester.pumpAndSettle();

    expect(find.text('Mã QR tra cứu'), findsNothing);
    expect(find.byKey(const ValueKey('open-lookup')), findsNothing);
  });

  testWidgets('f22_qr_shown_when_lookup_url_present', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-1': _detail(
          id: 'inv-1',
          status: InvoiceStatuses.issued,
          lookupUrl: 'https://cqt.gdt.gov.vn/tra-cuu',
        ),
      },
    );
    await _pump(tester, repo: repo);
    await tester.pumpAndSettle();

    expect(find.text('Mã QR tra cứu'), findsOneWidget);
    expect(find.text('Quét để tra cứu trên cổng thuế'), findsOneWidget);
    expect(find.byKey(const ValueKey('open-lookup')), findsOneWidget);
    expect(find.text('cqt.gdt.gov.vn'), findsOneWidget);
  });

  testWidgets('f22_retry_button_calls_repo', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-4': _detail(id: 'inv-4', status: InvoiceStatuses.error),
      },
    );
    await _pump(tester, repo: repo, id: 'inv-4');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('invoice-retry')));
    await tester.pumpAndSettle();

    expect(repo.retryCalls, ['inv-4']);
    expect(find.text(InvoiceDetailScreen.retrySuccessMessage), findsOneWidget);
  });

  testWidgets('f22_period_locked_shows_snack', (tester) async {
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      seed: {
        'inv-4': _detail(id: 'inv-4', status: InvoiceStatuses.error),
      },
      onRetry: (_) async =>
          const InvoiceRetryResult.fail(InvoiceRetryResult.periodLocked),
    );
    await _pump(tester, repo: repo, id: 'inv-4');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('invoice-retry')));
    await tester.pumpAndSettle();

    expect(repo.retryCalls, ['inv-4']);
    expect(find.text(InvoiceDetailScreen.periodLockedMessage), findsOneWidget);
    // Vẫn ở màn chi tiết (không pop).
    expect(find.text(InvoiceDetailScreen.title), findsOneWidget);
  });

  testWidgets('f22_loading_and_error_state', (tester) async {
    final gate = Completer<void>();
    var fail = true;
    final repo = FakeInvoiceDetailRepository(
      delay: Duration.zero,
      onGet: (id) async {
        await gate.future;
        if (fail) throw StateError('boom');
        return _detail(id: id, status: InvoiceStatuses.issued);
      },
    );

    await _pump(tester, repo: repo);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.text(InvoiceDetailScreen.errorMessage), findsOneWidget);

    fail = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsNothing);
    expect(find.text('Hóa đơn đã phát hành'), findsOneWidget);
  });
}
