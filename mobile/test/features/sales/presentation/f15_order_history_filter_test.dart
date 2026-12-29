import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/sales/data/drift_order_history_dao.dart';
import 'package:dt13_pos/features/sales/presentation/order_history_provider.dart';
import 'package:dt13_pos/features/sales/presentation/sales_history_screen.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/order_history_filter_dialog.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _fixture = [
  ('A1-261113-0001', '2026-11-13T05:00:00Z', OutboxState.done),
  ('A1-261113-0002', '2026-11-13T16:59:59.999999Z', OutboxState.pending),
  (
    'A1-261113-0007',
    '2026-11-13T16:59:59.999999Z',
    OutboxState.failedPermanent,
  ),
  ('A1-261114-0001', '2026-11-13T17:00:00Z', OutboxState.done),
  (
    'A1-261114-0002',
    '2026-11-14T16:59:59.999999Z',
    OutboxState.failedRetryable,
  ),
];

OrderHistoryFilter _filter({
  String code = '',
  OrderHistoryStatus? status,
  DateTime? day,
}) => (code: code, options: (fromVn: day, throughVn: day, status: status));

Future<DriftOrderHistoryDao> _seedHistory() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.transaction(() async {
    for (final (i, (code, createdAt, state)) in _fixture.indexed) {
      final key = '019a0000-0000-7000-8000-${i.toString().padLeft(12, '0')}';
      await db.insertOrder(
        OrdersCompanion.insert(
          id: code,
          idempotencyKey: key,
          tempNumber: code,
          totalVnd: 42000,
          createdAt: createdAt,
          devicePrefix: 'A1',
        ),
      );
      await db.insertOutboxEntry(
        OutboxCompanion.insert(
          idempotencyKey: key,
          payloadJson: '{}',
          state: state.dbValue,
          createdAt: createdAt,
          updatedAt: createdAt,
        ),
      );
    }
  });
  return DriftOrderHistoryDao(db);
}

typedef _DaoCall = ({int limit, int offset, OrderHistoryFilter filter});

class _RecordingDao implements OrderHistoryDao {
  _RecordingDao({this.respond});

  final OrderHistoryPage Function(_DaoCall)? respond;
  final List<_DaoCall> calls = [];

  @override
  Stream<OrderHistoryPage> watchPage({
    required int limit,
    required int offset,
    OrderHistoryFilter filter = noOrderHistoryFilter,
  }) {
    final call = (limit: limit, offset: offset, filter: filter);
    calls.add(call);
    return Stream.value(
      respond?.call(call) ??
          const OrderHistoryPage(entries: [], hasMore: false),
    );
  }
}

Future<void> _pumpHistory(WidgetTester tester, OrderHistoryDao dao) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        orderHistoryDaoProvider.overrideWithValue(dao),
        networkOnlineProvider.overrideWith((ref) => Stream.value(false)),
        outboxSummaryProvider.overrideWith(
          (ref) => Stream.value(OutboxSummary.empty),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const SalesHistoryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('F15 SQLite', () {
    late DriftOrderHistoryDao dao;
    setUp(() async => dao = await _seedHistory());

    Future<List<String>> codes(OrderHistoryFilter filter) async {
      final page = await dao
          .watchPage(limit: 30, offset: 0, filter: filter)
          .first;
      expect(page.hasMore, isFalse);
      return page.entries.map((order) => order.tempNumber).toList();
    }

    test('f15_loi', () async {
      expect(await codes(_filter(status: OrderHistoryStatus.error)), [
        'A1-261113-0007',
      ]);
    });

    test('f15_cho_gui', () async {
      final page = await dao
          .watchPage(
            limit: 30,
            offset: 0,
            filter: _filter(status: OrderHistoryStatus.waiting),
          )
          .first;
      expect(page.entries.map((order) => order.tempNumber), [
        'A1-261114-0002',
        'A1-261113-0002',
      ]);
      expect(page.entries.map((order) => order.outboxState), [
        OutboxState.failedRetryable,
        OutboxState.pending,
      ]);
    });

    test('f15_code', () async {
      expect(await codes(_filter(code: '0007')), ['A1-261113-0007']);
      expect(await codes(_filter(code: 'a1-261113-0007')), ['A1-261113-0007']);
      expect(await codes(_filter(code: '%')), isEmpty);
    });

    test('f15_and', () async {
      final day = DateTime(2026, 11, 14);
      expect(
        await codes(_filter(day: day, status: OrderHistoryStatus.waiting)),
        ['A1-261114-0002'],
      );
      expect(await codes(_filter(day: day)), [
        'A1-261114-0002',
        'A1-261114-0001',
      ]);
      expect(await codes(_filter(day: DateTime(2026, 11, 13))), [
        'A1-261113-0007',
        'A1-261113-0002',
        'A1-261113-0001',
      ]);
      expect(
        await codes(
          _filter(day: day, status: OrderHistoryStatus.waiting, code: '0001'),
        ),
        isEmpty,
      );
    });

    test('f15_empty: xóa lọc đọc lại đủ năm đơn', () async {
      expect(await codes(_filter(code: 'zzzz')), isEmpty);
      expect(
        await codes(noOrderHistoryFilter),
        unorderedEquals(_fixture.map((order) => order.$1)),
      );
    });

    test('hasMore và offset chỉ đếm các đơn khớp', () async {
      final filter = _filter(status: OrderHistoryStatus.waiting);
      final first = await dao
          .watchPage(limit: 1, offset: 0, filter: filter)
          .first;
      final second = await dao
          .watchPage(limit: 1, offset: 1, filter: filter)
          .first;
      expect(first.entries.single.tempNumber, 'A1-261114-0002');
      expect(first.hasMore, isTrue);
      expect(second.entries.single.tempNumber, 'A1-261113-0002');
      expect(second.hasMore, isFalse);
    });
  });

  test('f15_debounce: ba ký tự trong 200 ms tạo một lần tìm', () {
    fakeAsync((time) {
      final dao = _RecordingDao();
      final container = ProviderContainer(
        overrides: [orderHistoryDaoProvider.overrideWithValue(dao)],
      );
      final listener = container.listen(orderHistoryPageProvider, (_, _) {});
      try {
        time.flushMicrotasks();
        final controller = container.read(orderHistoryQueryProvider.notifier);
        controller.goToOffset(30);
        time.elapse(Duration.zero);
        expect(dao.calls.last.offset, 30);
        dao.calls.clear(); // Không tính query mở màn và lật trang.

        controller.search('0');
        time.elapse(const Duration(milliseconds: 100));
        controller.search('00');
        time.elapse(const Duration(milliseconds: 100));
        controller.search('007');
        expect(dao.calls, isEmpty);
        time.elapse(const Duration(milliseconds: 299));
        expect(dao.calls, isEmpty);
        time.elapse(const Duration(milliseconds: 1));
        expect(dao.calls, [
          (limit: 30, offset: 0, filter: _filter(code: '007')),
        ]);
        time.elapse(const Duration(seconds: 1));
        expect(dao.calls, hasLength(1));

        controller.goToOffset(30);
        time.elapse(Duration.zero);
        controller.setOptions(
          _filter(status: OrderHistoryStatus.waiting).options,
        );
        time.elapse(Duration.zero);
        expect(dao.calls.last, (
          limit: 30,
          offset: 0,
          filter: _filter(code: '007', status: OrderHistoryStatus.waiting),
        ));

        controller.search('zzzz');
        controller.clearFilters();
        time.elapse(const Duration(milliseconds: 300));
        expect(dao.calls.last, (
          limit: 30,
          offset: 0,
          filter: noOrderHistoryFilter,
        ));
        expect(dao.calls.where((call) => call.filter.code == 'zzzz'), isEmpty);
      } finally {
        listener.close();
        container.dispose();
      }
    });
  });

  group('F15: lọc theo thời gian', () {
    // 14/11/2026 10:00 giờ VN.
    final fixedNow = DateTime.utc(2026, 11, 14, 3);

    Future<_RecordingDao> openFilter(WidgetTester tester) async {
      final dao = _RecordingDao();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            orderHistoryDaoProvider.overrideWithValue(dao),
            clockProvider.overrideWithValue(_FixedClock(fixedNow)),
            networkOnlineProvider.overrideWith((ref) => Stream.value(false)),
            outboxSummaryProvider.overrideWith(
              (ref) => Stream.value(OutboxSummary.empty),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SalesHistoryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bộ lọc'));
      await tester.pumpAndSettle();
      return dao;
    }

    Future<void> apply(WidgetTester tester) async {
      final button = find.text('Áp dụng');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Future<void> pickDay(WidgetTester tester, Key field, String day) async {
      await tester.ensureVisible(find.byKey(field));
      await tester.tap(find.byKey(field));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text(day));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    testWidgets('có đủ 4 lựa chọn: 7 ngày, 30 ngày, 1 tháng, Tùy chỉnh', (
      tester,
    ) async {
      await openFilter(tester);
      for (final label in ['7 ngày', '30 ngày', '1 tháng', 'Tùy chỉnh']) {
        expect(find.text(label), findsOneWidget);
      }
    });

    testWidgets('7 ngày = 6 ngày trước đến hôm nay', (tester) async {
      final dao = await openFilter(tester);
      await tester.tap(find.text('7 ngày'));
      await tester.pump();
      await apply(tester);
      final options = dao.calls.last.filter.options;
      expect(options.fromVn, DateTime.utc(2026, 11, 8));
      expect(options.throughVn, DateTime.utc(2026, 11, 14));
    });

    testWidgets('30 ngày = 29 ngày trước đến hôm nay', (tester) async {
      final dao = await openFilter(tester);
      await tester.tap(find.text('30 ngày'));
      await tester.pump();
      await apply(tester);
      final options = dao.calls.last.filter.options;
      expect(options.fromVn, DateTime.utc(2026, 10, 16));
      expect(options.throughVn, DateTime.utc(2026, 11, 14));
    });

    testWidgets('1 tháng = từ ngày 1 của tháng này đến hôm nay', (
      tester,
    ) async {
      final dao = await openFilter(tester);
      await tester.tap(find.text('1 tháng'));
      await tester.pump();
      await apply(tester);
      final options = dao.calls.last.filter.options;
      expect(options.fromVn, DateTime.utc(2026, 11));
      expect(options.throughVn, DateTime.utc(2026, 11, 14));
    });

    testWidgets('Tùy chỉnh: bấm ô ngày mở lịch, chọn xong áp dụng', (
      tester,
    ) async {
      final dao = await openFilter(tester);
      await tester.tap(find.text('Tùy chỉnh'));
      await tester.pump();

      await pickDay(tester, OrderHistoryFilterDialog.startKey, '10');
      await pickDay(tester, OrderHistoryFilterDialog.endKey, '12');

      await apply(tester);
      final options = dao.calls.last.filter.options;
      expect(options.fromVn, DateTime.utc(2026, 11, 10));
      expect(options.throughVn, DateTime.utc(2026, 11, 12));
    });

    testWidgets('đổi ngày bắt đầu sau ngày kết thúc → kéo ngày kết thúc theo', (
      tester,
    ) async {
      final dao = await openFilter(tester);
      await tester.tap(find.text('Tùy chỉnh'));
      await tester.pump();

      await pickDay(tester, OrderHistoryFilterDialog.endKey, '5');
      await pickDay(tester, OrderHistoryFilterDialog.startKey, '12');

      await apply(tester);
      final options = dao.calls.last.filter.options;
      expect(options.fromVn, DateTime.utc(2026, 11, 12));
      expect(options.throughVn!.isBefore(options.fromVn!), isFalse);
    });

    testWidgets('lọc xong về trang đầu và giữ trạng thái Chờ gửi', (
      tester,
    ) async {
      final dao = await openFilter(tester);
      await tester.tap(find.text('7 ngày'));
      final waiting = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Chờ gửi'),
      );
      await tester.ensureVisible(waiting);
      await tester.tap(waiting);
      await apply(tester);
      expect(dao.calls.last.offset, 0);
      expect(dao.calls.last.filter.options.status, OrderHistoryStatus.waiting);
    });
  });
  testWidgets('f15_empty: widget có Xóa lọc và hiện lại năm đơn', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final dao = await tester.runAsync(_seedHistory);
    final all = await tester.runAsync(
      () => dao!.watchPage(limit: 30, offset: 0).first,
    );
    final missing = await tester.runAsync(
      () => dao!
          .watchPage(limit: 30, offset: 0, filter: _filter(code: 'zzzz'))
          .first,
    );
    final recording = _RecordingDao(
      respond: (call) => call.filter.code == 'zzzz' ? missing! : all!,
    );
    await _pumpHistory(tester, recording);
    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy đơn'), findsOneWidget);
    expect(find.text('Xóa lọc'), findsOneWidget);
    for (final order in _fixture) {
      expect(find.text(order.$1), findsNothing);
    }

    await tester.tap(find.text('Xóa lọc'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(find.text('Xóa lọc'), findsNothing);
    for (final order in _fixture) {
      expect(find.text(order.$1), findsOneWidget);
    }
    expect(recording.calls.map((call) => call.filter.code), ['', 'zzzz', '']);
  });
}

class _FixedClock implements Clock {
  const _FixedClock(this.value);

  final DateTime value;

  @override
  DateTime nowUtc() => value;
}
