import 'dart:async';

import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/core/widgets/status_chip.dart';
import 'package:dt13_pos/features/sales/presentation/order_history_provider.dart';
import 'package:dt13_pos/features/sales/presentation/sales_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _offline = 'Không có mạng. Đơn vẫn lưu trên máy.';
const _sameDay = '2026-11-23T16:30:00Z';
const _nextDay = '2026-11-23T17:00:00Z';
const _morning = '2026-11-23T23:30:00Z';

OrderHistoryEntry _entry(String id, String createdAt, OutboxState state) =>
    OrderHistoryEntry(
      id: id,
      tempNumber: 'DEV-261124-$id',
      totalVnd: 42000,
      createdAtUtc: DateTime.parse(createdAt),
      outboxState: state,
    );

final class _FakeHistoryDao implements OrderHistoryDao {
  _FakeHistoryDao(this._response);

  final Stream<OrderHistoryPage> Function(int offset) _response;
  final List<({int limit, int offset})> calls = [];

  @override
  Stream<OrderHistoryPage> watchPage({
    required int limit,
    required int offset,
    OrderHistoryFilter filter = noOrderHistoryFilter,
  }) {
    calls.add((limit: limit, offset: offset));
    return _response(offset);
  }
}

Future<void> _pumpHistory(
  WidgetTester tester,
  _FakeHistoryDao dao, {
  bool online = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        orderHistoryDaoProvider.overrideWithValue(dao),
        networkOnlineProvider.overrideWith((ref) => Stream.value(online)),
        outboxSummaryProvider.overrideWith(
          (ref) =>
              Stream.value(const OutboxSummary(waiting: 1, needsReview: 0)),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const SalesHistoryScreen(),
      ),
    ),
  );
}

void main() {
  test('f14_same_day', () {
    expect(vnCalendarDayLabel(DateTime.parse(_sameDay)), '23/11/2026');
  });

  test('f14_next_day', () {
    expect(vnCalendarDayLabel(DateTime.parse(_nextDay)), '24/11/2026');
  });

  test('f14_morning', () {
    expect(vnCalendarDayLabel(DateTime.parse(_morning)), '24/11/2026');
  });

  testWidgets('f14_map: ba đơn, ba nhãn chữ và nhóm ngày', (tester) async {
    final dao = _FakeHistoryDao(
      (_) => Stream.value(
        OrderHistoryPage(
          entries: [
            _entry('3', _morning, OutboxState.failedPermanent),
            _entry('2', _nextDay, OutboxState.pending),
            _entry('1', _sameDay, OutboxState.done),
          ],
          hasMore: false,
        ),
      ),
    );
    await _pumpHistory(tester, dao, online: true);
    await tester.pumpAndSettle();

    expect(find.text('Chờ gửi: 1'), findsOneWidget);
    final chips = find.byType(StatusChip);
    expect(chips, findsNWidgets(3));
    for (final (id, label) in [
      ('1', 'Đã đồng bộ'),
      ('2', 'Chờ gửi'),
      ('3', 'Lỗi'),
    ]) {
      final chip = find.descendant(
        of: find.byKey(ValueKey(id)),
        matching: chips,
      );
      expect(
        find.descendant(of: chip, matching: find.text(label)),
        findsOneWidget,
      );
    }
    final orderedLabels = [
      '24/11/2026',
      '06:30',
      '00:00',
      '23/11/2026',
      '23:30',
    ];
    var previousY = 0.0;
    for (final label in orderedLabels) {
      final text = find.text(label);
      expect(text, findsOneWidget);
      final y = tester.getTopLeft(text).dy;
      expect(y, greaterThan(previousY));
      previousY = y;
    }
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('06:30'), findsOneWidget);
    expect(find.text('23:30'), findsOneWidget);
    expect(dao.calls, [(limit: 30, offset: 0)]);
  });

  testWidgets('f14_states: loading, lỗi, Thử lại, rỗng; banner luôn hiện', (
    tester,
  ) async {
    final first = StreamController<OrderHistoryPage>();
    final retry = StreamController<OrderHistoryPage>();
    var attempts = 0;
    final dao = _FakeHistoryDao(
      (_) => attempts++ == 0 ? first.stream : retry.stream,
    );
    addTearDown(first.close);
    addTearDown(retry.close);

    await _pumpHistory(tester, dao);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(_offline), findsOneWidget);

    first.addError(StateError('DB lỗi'));
    await tester.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.text(_offline), findsOneWidget);

    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    retry.add(const OrderHistoryPage(entries: [], hasMore: false));
    await tester.pumpAndSettle();
    expect(find.text('Chưa có đơn'), findsOneWidget);
    expect(find.text(_offline), findsOneWidget);
    expect(dao.calls, [(limit: 30, offset: 0), (limit: 30, offset: 0)]);
  });

  testWidgets('f14_paging: limit 30, offset 0 → 30 → 0', (tester) async {
    final dao = _FakeHistoryDao(
      (offset) => Stream.value(
        OrderHistoryPage(
          entries: [
            _entry(
              offset == 0 ? '2' : '1',
              offset == 0 ? _nextDay : _sameDay,
              offset == 0 ? OutboxState.sending : OutboxState.failedRetryable,
            ),
          ],
          hasMore: offset == 0,
        ),
      ),
    );
    await _pumpHistory(tester, dao);
    await tester.pumpAndSettle();
    expect(find.text('DEV-261124-2'), findsOneWidget);
    expect(find.text('Chờ gửi'), findsOneWidget);
    expect(find.text('Trang trước'), findsNothing);

    await tester.tap(find.text('Trang sau'));
    await tester.pumpAndSettle();
    expect(find.text('DEV-261124-1'), findsOneWidget);
    expect(find.text('Chờ gửi'), findsOneWidget);
    expect(find.text('Trang sau'), findsNothing);

    await tester.tap(find.text('Trang trước'));
    await tester.pumpAndSettle();
    expect(find.text('DEV-261124-2'), findsOneWidget);
    expect(dao.calls, [
      (limit: 30, offset: 0),
      (limit: 30, offset: 30),
      (limit: 30, offset: 0),
    ]);
  });
}
