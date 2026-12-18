import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/ports/order_detail_dao.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/sales/data/drift_order_detail_dao.dart';
import 'package:dt13_pos/features/sales/presentation/order_detail_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';

const _orderId = 'order-1';
const _orderKey = '019a0000-0000-7000-8000-000000000001';
const _tempNumber = 'A1-261114-1';
const _createdAt = '2026-11-13T17:04:00.000Z';
const _retryAt = '2026-11-14T03:45:00.123Z';
const _offline = 'Không có mạng. Đơn vẫn lưu trên máy.';
const _retryableLabel = 'Chưa gửi được. Máy sẽ tự gửi lại khi có mạng.';
const _permanentLabel =
    'Không gửi được. Bấm Gửi lại hoặc xem mã lỗi. (http_422)';

final class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime nowUtc() => DateTime.parse('2026-11-14T03:45:00.123456Z');
}

final class _ReadErrorDao implements OrderDetailDao {
  int reads = 0;

  @override
  Stream<SavedOrderDetail?> watchDetail(String orderId) =>
      ++reads == 1 ? Stream.error(StateError('DB lỗi')) : Stream.value(null);

  @override
  Future<bool> queueRetry(String orderId, {required DateTime nowUtc}) async =>
      false;
}

Future<void> _seed(AppDatabase db) => db.transaction(() async {
  await db
      .into(db.products)
      .insert(
        ProductsCompanion.insert(
          id: 'meal-1',
          name: 'Cơm sườn',
          unitPriceVnd: 42000,
          unitLabel: 'phần',
          updatedAt: _createdAt,
        ),
      );
  await db.insertOrder(
    OrdersCompanion.insert(
      id: _orderId,
      idempotencyKey: _orderKey,
      tempNumber: _tempNumber,
      totalVnd: 42000,
      paymentMethod: Value(PaymentMethod.cash.dbValue),
      createdAt: _createdAt,
      devicePrefix: 'A1',
    ),
  );
  await db.insertOrderItem(
    OrderItemsCompanion.insert(
      id: 'line-1',
      orderId: _orderId,
      productId: 'meal-1',
      nameSnapshot: 'Cơm sườn',
      unitPriceVnd: 42000,
      quantity: 1,
      lineTotalVnd: 42000,
    ),
  );
  await db.insertOutboxEntry(
    OutboxCompanion.insert(
      idempotencyKey: _orderKey,
      payloadJson: '{"id":"order-1"}',
      state: OutboxState.pending.dbValue,
      createdAt: _createdAt,
      updatedAt: _createdAt,
    ),
  );
});

Future<void> _setOutbox(AppDatabase db, OutboxState state) async {
  await db
      .update(db.outbox)
      .write(
        OutboxCompanion(
          state: Value(state.dbValue),
          attemptCount: const Value(3),
          nextAttemptAt: const Value('2026-11-14T04:00:00.000Z'),
          lastErrorCode: const Value('http_422'),
        ),
      );
}

Future<ProviderContainer> _pumpRoute(
  WidgetTester tester,
  AppDatabase db, {
  String? location,
  OrderDetailDao? dao,
}) async {
  await tester.binding.setSurfaceSize(const Size(700, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      ...authTestOverrides(
        store: MemorySessionStore(session()),
        withClock: false,
      ),
      clockProvider.overrideWithValue(const _FixedClock()),
      networkOnlineProvider.overrideWith((ref) => Stream.value(false)),
      if (dao != null) orderDetailDaoProvider.overrideWithValue(dao),
    ],
  );
  addTearDown(container.dispose);
  final router = container.read(appRouterProvider);
  router.go(location ?? AppRoutes.historyDetailLocation(_orderId));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  return container;
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await _seed(db);
  });

  testWidgets('f16_snapshot_name: mở chi tiết từ Lịch sử, giữ tên lúc bán', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await db
          .update(db.products)
          .write(const ProductsCompanion(name: Value('Đã đổi')));
      expect((await db.select(db.products).getSingle()).name, 'Đã đổi');
    });
    final container = await _pumpRoute(tester, db, location: AppRoutes.history);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_tempNumber));
    await tester.pumpAndSettle();

    expect(
      container.read(appRouterProvider).state.uri.path,
      '/history/$_orderId',
    );
    expect(find.text('Cơm sườn'), findsOneWidget);
    expect(find.text('Đã đổi'), findsNothing);
    expect(find.text('Đã lưu lúc 00:04'), findsOneWidget);
    expect(find.text('14/11/2026'), findsOneWidget);
    expect(find.text(_offline), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Lịch sử bán hàng'), findsOneWidget);
  });

  for (final (state, label) in [
    (OutboxState.failedRetryable, _retryableLabel),
    (OutboxState.failedPermanent, _permanentLabel),
  ]) {
    testWidgets('f16_retry_keeps_key: ${state.dbValue}', (tester) async {
      final before = (await tester.runAsync(() async {
        await _setOutbox(db, state);
        return (
          outbox: await db.select(db.outbox).getSingle(),
          order: await db.select(db.orders).getSingle(),
          item: await db.select(db.orderItems).getSingle(),
        );
      }))!;
      final container = await _pumpRoute(tester, db);
      var requests = 0;
      final subscription = container
          .read(syncRequestHubProvider)
          .requests
          .listen((_) => requests++);
      addTearDown(subscription.cancel);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      final retry = find.text('Gửi lại');
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('Đang chờ gửi'), findsOneWidget);
      expect(retry, findsNothing);
      expect(requests, 1);

      await tester.runAsync(() async {
        final rows = await db.select(db.outbox).get();
        expect(
          rows.where(
            (row) => row.idempotencyKey == before.outbox.idempotencyKey,
          ),
          hasLength(1),
        );
        final after = rows.single;
        expect(after.id, before.outbox.id);
        expect(after.idempotencyKey, before.outbox.idempotencyKey);
        expect(after.payloadJson, before.outbox.payloadJson);
        expect(after.state, OutboxState.pending.dbValue);
        expect(after.nextAttemptAt, isNull);
        expect(after.attemptCount, 3);
        expect(after.updatedAt, _retryAt);
        expect(await db.select(db.orders).getSingle(), before.order);
        expect(await db.select(db.orderItems).getSingle(), before.item);
      });
    });
  }

  testWidgets('f16_no_edit_button', (tester) async {
    await _pumpRoute(tester, db);
    await tester.pumpAndSettle();
    expect(find.text('Đơn đã lưu, không sửa trên máy.'), findsOneWidget);
    expect(find.text('Sửa'), findsNothing);
    expect(find.text('Xóa'), findsNothing);
    expect(find.text('Hoàn trả'), findsNothing);
  });

  testWidgets('f16_timeline: theo dõi trạng thái worker, không có Gửi lại', (
    tester,
  ) async {
    await _pumpRoute(tester, db);
    await tester.pumpAndSettle();
    expect(find.text('Đang chờ gửi'), findsOneWidget);
    expect(find.text('Gửi lại'), findsNothing);
    for (final (state, label) in [
      (OutboxState.sending, 'Đang gửi'),
      (OutboxState.done, 'Đã gửi'),
    ]) {
      await _setOutbox(db, state);
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text('Gửi lại'), findsNothing);
    }
  });

  test('f16_retry_ignores_non_failed_or_missing', () async {
    final dao = DriftOrderDetailDao(db);
    final now = const _FixedClock().nowUtc();
    for (final state in [
      OutboxState.pending,
      OutboxState.sending,
      OutboxState.done,
    ]) {
      await _setOutbox(db, state);
      final before = await db.select(db.outbox).getSingle();
      expect(await dao.queueRetry(_orderId, nowUtc: now), isFalse);
      expect(await db.select(db.outbox).getSingle(), before);
    }
    await _setOutbox(db, OutboxState.failedPermanent);
    expect(await dao.queueRetry('unknown', nowUtc: now), isFalse);
    expect(
      (await db.select(db.outbox).getSingle()).state,
      OutboxState.failedPermanent.dbValue,
    );
  });

  testWidgets('f16_missing: ID không có trong SQLite, không throw', (
    tester,
  ) async {
    await _pumpRoute(
      tester,
      db,
      location: AppRoutes.historyDetailLocation('unknown'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.text('Không thấy đơn'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.text(_offline), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('f16_empty: đơn có mặt nhưng không có dòng hàng', (tester) async {
    await tester.runAsync(() => db.delete(db.orderItems).go());
    await _pumpRoute(tester, db);
    await tester.pumpAndSettle();
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('Đơn không có món'), findsOneWidget);
    expect(find.text(_tempNumber), findsOneWidget);
  });

  testWidgets('f16_read_error: có loading và Thử lại', (tester) async {
    final dao = _ReadErrorDao();
    await _pumpRoute(tester, db, dao: dao);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Không đọc được đơn đã lưu trên máy.'), findsOneWidget);
    expect(find.text(_offline), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(dao.reads, 2);
    expect(find.text('Không thấy đơn'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
