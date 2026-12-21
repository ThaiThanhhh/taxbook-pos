import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/outbox_queue_entry.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/features/sync/presentation/outbox_queue_provider.dart';
import 'package:dt13_pos/features/sync/presentation/sync_status_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

OutboxQueueEntry _entry({
  required int seq,
  required String id,
  required String temp,
  required OutboxState state,
  int total = 75000,
  String createdAt = '2026-11-14T02:52:00.000Z',
}) => OutboxQueueEntry(
  localSeq: seq,
  orderId: id,
  tempNumber: temp,
  totalVnd: total,
  createdAtUtc: DateTime.parse(createdAt).toUtc(),
  state: state,
);

Future<GoRouter> _pumpScreen(
  WidgetTester tester, {
  required AsyncValue<List<OutboxQueueEntry>> queue,
  SyncRequestHub? hub,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: AppRoutes.syncStatus,
    routes: [
      GoRoute(
        path: AppRoutes.syncStatus,
        builder: (_, _) => const SyncStatusScreen(),
      ),
      GoRoute(
        path: AppRoutes.historyDetail,
        builder: (_, state) => Scaffold(
          body: Text('detail:${state.pathParameters['id']}'),
        ),
      ),
      GoRoute(
        path: AppRoutes.history,
        builder: (_, _) => const Scaffold(body: Text('history')),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        outboxQueueProvider.overrideWith((ref) {
          if (queue.hasError) {
            return Stream<List<OutboxQueueEntry>>.error(queue.error!);
          }
          if (!queue.hasValue) {
            return const Stream<List<OutboxQueueEntry>>.empty();
          }
          return Stream.value(queue.requireValue);
        }),
        if (hub != null) syncRequestHubProvider.overrideWithValue(hub),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pump();
  await tester.pump();
  return router;
}

void main() {
  testWidgets('f18_empty_state_shows_no_pending', (tester) async {
    await _pumpScreen(tester, queue: const AsyncData(<OutboxQueueEntry>[]));
    await tester.pumpAndSettle();

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text(SyncStatusScreen.emptyTitle), findsOneWidget);
    expect(find.text('Chờ gửi  (0)'), findsOneWidget);
    expect(
      find.text(SyncStatusScreen.retryAllCtaLabel(0)),
      findsOneWidget,
    );
    // CTA disabled khi không có đơn.
    final cta = tester.widget<FilledButton>(
      find.widgetWithText(
        FilledButton,
        SyncStatusScreen.retryAllCtaLabel(0),
      ),
    );
    expect(cta.onPressed, isNull);
  });

  testWidgets('f18_shows_pending_rows_with_correct_chip_color', (tester) async {
    final entries = [
      _entry(seq: 1, id: 'o1', temp: 'TT-0001', state: OutboxState.pending),
      _entry(seq: 2, id: 'o2', temp: 'TT-0002', state: OutboxState.sending),
      _entry(
        seq: 3,
        id: 'o3',
        temp: 'TT-0003',
        state: OutboxState.failedRetryable,
      ),
    ];
    await _pumpScreen(tester, queue: AsyncData(entries));
    await tester.pumpAndSettle();

    expect(find.text('Chờ gửi  (3)'), findsOneWidget);
    expect(find.text('TT-0001'), findsOneWidget);
    expect(find.text('TT-0002'), findsOneWidget);
    expect(find.text('TT-0003'), findsOneWidget);

    // 2 pending/sending → "Chờ gửi"; 1 error → "Lỗi — thử lại".
    expect(find.text('Chờ gửi'), findsNWidgets(2));
    expect(find.text('Lỗi — thử lại'), findsOneWidget);

    Text chipText(String label) => tester.widget<Text>(find.text(label).last);
    // Chip pending: warning trên warningContainer.
    final pending = chipText('Chờ gửi');
    expect(pending.style?.color, AppColors.warning);
    // Chip lỗi: error trên errorLight.
    final error = chipText('Lỗi — thử lại');
    expect(error.style?.color, AppColors.error);

    // Nền chip: Container bọc Text.
    Container chipBg(Finder textFinder) {
      return tester.widget<Container>(
        find
            .ancestor(of: textFinder, matching: find.byType(Container))
            .first,
      );
    }

    expect(
      (chipBg(find.text('Chờ gửi').first).decoration as BoxDecoration?)?.color,
      AppColors.warningContainer,
    );
    expect(
      (chipBg(find.text('Lỗi — thử lại')).decoration as BoxDecoration?)?.color,
      AppColors.errorLight,
    );
  });

  testWidgets('f18_retry_all_button_calls_trigger', (tester) async {
    final hub = SyncRequestHub();
    addTearDown(hub.close);
    var calls = 0;
    final sub = hub.requests.listen((_) => calls++);
    addTearDown(sub.cancel);

    await _pumpScreen(
      tester,
      hub: hub,
      queue: AsyncData([
        _entry(seq: 1, id: 'o1', temp: 'TT-0001', state: OutboxState.pending),
      ]),
    );
    await tester.pumpAndSettle();

    // Nút text trên header.
    await tester.tap(find.text('Gửi lại tất cả'));
    await tester.pump();
    expect(calls, 1);

    // CTA full-width.
    await tester.tap(
      find.widgetWithText(
        FilledButton,
        SyncStatusScreen.retryAllCtaLabel(1),
      ),
    );
    await tester.pump();
    expect(calls, 2);
  });

  testWidgets('f18_tap_row_navigates_to_detail', (tester) async {
    final router = await _pumpScreen(
      tester,
      queue: AsyncData([
        _entry(seq: 1, id: 'order-42', temp: 'TT-0042', state: OutboxState.pending),
      ]),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('order-42')));
    await tester.pumpAndSettle();

    expect(router.state.uri.path, AppRoutes.historyDetailLocation('order-42'));
    expect(find.text('detail:order-42'), findsOneWidget);
  });

  testWidgets('f18_cta_text_includes_count', (tester) async {
    await _pumpScreen(
      tester,
      queue: AsyncData([
        _entry(seq: 1, id: 'a', temp: 'TT-0001', state: OutboxState.pending),
        _entry(seq: 2, id: 'b', temp: 'TT-0002', state: OutboxState.pending),
        _entry(
          seq: 3,
          id: 'c',
          temp: 'TT-0003',
          state: OutboxState.failedPermanent,
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text(SyncStatusScreen.retryAllCtaLabel(3)), findsOneWidget);
    expect(find.textContaining('3 đơn'), findsWidgets);
    expect(find.text('Chờ gửi  (3)'), findsOneWidget);
  });
}
