import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/db/drift_order_write_dao.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/ports/network_status.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/core/utils/uuid_v7_id_generator.dart';
import 'package:dt13_pos/features/sales/domain/cart_calc.dart';
import 'package:dt13_pos/features/sales/domain/save_order.dart';
import 'package:dt13_pos/features/sync/data/drift_outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/outbox_worker.dart';
import 'package:dt13_pos/features/sync/domain/sync_coordinator.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';
import 'package:flutter_test/flutter_test.dart';

/// Một Clock duy nhất cho cả SaveOrder, worker và coordinator.
final class _FakeClock implements Clock {
  _FakeClock(this.now);

  DateTime now;

  void advance(Duration d) => now = now.add(d);

  @override
  DateTime nowUtc() => now;
}

/// Mạng giả: [emit] đẩy sự kiện như connectivity_plus, không cần máy.
final class _FakeNetwork implements NetworkStatus {
  _FakeNetwork({required this._online});

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  bool _online;

  void emit(bool value) {
    _online = value;
    _controller.add(value);
  }

  /// Đổi trạng thái không phát sự kiện (mạng lên khi app nằm nền).
  void setSilently({required bool online}) => _online = online;

  Future<void> close() => _controller.close();

  @override
  bool get isOnline => _online;

  @override
  Stream<bool> get online => _controller.stream;
}

/// Server giả theo Idempotency-Key; đếm số lần gửi từng key.
final class _FakeServer implements SyncRemote {
  final List<String> calls = [];

  /// Nếu có, mỗi lần send đứng chờ cổng này (giữ lượt đang chạy).
  Completer<void>? gate;

  int callsFor(String key) => calls.where((k) => k == key).length;

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async {
    calls.add(idempotencyKey);
    final pending = gate;
    if (pending != null) await pending.future;
    return const SyncAck(statusCode: 201, orderId: 'srv-1');
  }
}

/// 10:00 giờ Việt Nam ngày 29/11/2026.
DateTime _t0() => DateTime.utc(2026, 11, 29, 3);

const _comSuon = CartLine(
  productId: 'com-suon',
  name: 'Cơm sườn',
  unitPriceVnd: 45000,
  quantity: 1,
);

/// Đủ bộ máy F12 trên DB in-memory thật.
final class _Rig {
  _Rig._(this.db, this.clock, this.network, this.server, this.hub);

  final AppDatabase db;
  final _FakeClock clock;
  final _FakeNetwork network;
  final _FakeServer server;
  final SyncRequestHub hub;
  int auxiliaryReplayCalls = 0;

  late final OutboxWorker worker = OutboxWorker(
    store: DriftOutboxStore(db),
    remote: server,
    clock: clock,
    random: Random(12),
  );

  late final SyncCoordinator coordinator = SyncCoordinator(
    worker: worker,
    store: DriftOutboxStore(db),
    network: network,
    clock: clock,
    saveRequests: hub.requests,
    replayAuxiliary: () async {
      auxiliaryReplayCalls++;
    },
    onError: (error, stackTrace) => fail('Lỗi không mong đợi: $error'),
  );

  late final SaveOrder saveOrder = SaveOrder(
    dao: DriftOrderWriteDao(db),
    clock: clock,
    ids: UuidV7IdGenerator(clock),
    devicePrefix: 'A1',
    syncTrigger: hub,
  );

  static Future<_Rig> open({required bool online}) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.open();
    final rig = _Rig._(
      db,
      _FakeClock(_t0()),
      _FakeNetwork(online: online),
      _FakeServer(),
      SyncRequestHub(),
    );
    addTearDown(() async {
      await rig.coordinator.dispose();
      await rig.network.close();
      await rig.hub.close();
      await db.close();
    });
    return rig;
  }

  Future<SavedOrder> sellOne() => saveOrder(
    const [_comSuon],
    orderDiscountBp: 0,
    paymentMethod: PaymentMethod.cash,
  );

  /// Cho các listener stream và lượt worker chạy xong.
  Future<void> settle() async {
    await pumpEventQueue();
    await coordinator.idle;
    await pumpEventQueue();
  }

  Future<OutboxRow> outboxRow(String key) => (db.select(
    db.outbox,
  )..where((o) => o.idempotencyKey.equals(key))).getSingle();

  Future<int> waiting() async => (await db.watchOutboxSummary().first).waiting;
}

void main() {
  test('f12_offline_save', () async {
    final rig = await _Rig.open(online: false);
    await rig.coordinator.start();

    final saved = await rig.sellOne();
    await rig.settle();

    expect(await rig.waiting(), 1);
    expect(rig.server.calls, isEmpty, reason: 'offline không được gọi send');
    expect(rig.coordinator.runCount, 0);
    final row = await rig.outboxRow(saved.idempotencyKey);
    expect(row.state, OutboxState.pending.dbValue);
    expect(row.attemptCount, 0);
  });

  test('f12_start_replays_durable_auxiliary_queue_when_online', () async {
    final rig = await _Rig.open(online: true);
    await rig.coordinator.start();
    await rig.settle();

    expect(rig.auxiliaryReplayCalls, 1);
  });

  test('f12_save_online_triggers_send', () async {
    final rig = await _Rig.open(online: true);
    await rig.coordinator.start();
    await rig.settle();

    final saved = await rig.sellOne();
    await rig.settle();

    expect(rig.server.callsFor(saved.idempotencyKey), 1);
    expect(await rig.waiting(), 0);
    final row = await rig.outboxRow(saved.idempotencyKey);
    expect(row.state, OutboxState.done.dbValue);
  });

  test('f12_flap', () async {
    final rig = await _Rig.open(online: false);
    await rig.coordinator.start();
    final saved = await rig.sellOne();
    await rig.settle();
    expect(rig.server.calls, isEmpty);

    // Giữ lượt đầu đang gửi để hai sự kiện online thật sự chồng nhau.
    final gate = Completer<void>();
    rig.server.gate = gate;

    rig.network.emit(true);
    rig.network.emit(false);
    rig.network.emit(true);
    rig.network.emit(true);
    await pumpEventQueue();

    expect(rig.server.callsFor(saved.idempotencyKey), 1);

    // Gọi thẳng worker giữa chừng: mutex F11 vẫn chặn lượt kép.
    final direct = await rig.worker.run();
    expect(direct.skipped, isTrue);

    rig.server.gate = null;
    gate.complete();
    await rig.settle();

    expect(rig.server.callsFor(saved.idempotencyKey), 1);
    final row = await rig.outboxRow(saved.idempotencyKey);
    expect(row.state, OutboxState.done.dbValue);
    expect(row.attemptCount, 1);
  });

  test('f12_start_reclaims_stale_before_first_run', () async {
    final rig = await _Rig.open(online: false);
    final saved = await rig.sellOne();
    // Giả lập app chết giữa lúc gửi, 3 phút trước khi mở lại.
    await rig.db.customUpdate(
      'UPDATE outbox SET state = ?, updated_at = ? WHERE idempotency_key = ?',
      variables: [
        Variable<String>(OutboxState.sending.dbValue),
        Variable<String>(outboxIso(_t0().subtract(const Duration(minutes: 3)))),
        Variable<String>(saved.idempotencyKey),
      ],
      updates: {rig.db.outbox},
    );

    await rig.coordinator.start();
    await rig.settle();

    final row = await rig.outboxRow(saved.idempotencyKey);
    expect(row.state, OutboxState.pending.dbValue);
    expect(row.lastErrorCode, 'stale_sending');
    expect(rig.server.calls, isEmpty);
  });

  test('f12_resume_resets', () async {
    final rig = await _Rig.open(online: false);
    final saved = await rig.sellOne();
    // Mục đang `sending` mới cập nhật lúc t0: chưa treo khi mở app.
    await rig.db.customUpdate(
      'UPDATE outbox SET state = ?, updated_at = ? WHERE idempotency_key = ?',
      variables: [
        Variable<String>(OutboxState.sending.dbValue),
        Variable<String>(outboxIso(_t0())),
        Variable<String>(saved.idempotencyKey),
      ],
      updates: {rig.db.outbox},
    );
    await rig.coordinator.start();
    await rig.settle();
    expect(
      (await rig.outboxRow(saved.idempotencyKey)).state,
      OutboxState.sending.dbValue,
    );

    // App nằm nền 3 phút rồi quay lại, vẫn chưa có mạng.
    rig.clock.advance(const Duration(minutes: 3));
    rig.coordinator.onResume();
    await rig.settle();

    expect(
      (await rig.outboxRow(saved.idempotencyKey)).state,
      OutboxState.pending.dbValue,
    );
    expect(rig.server.calls, isEmpty);

    // Có mạng lại: gửi đúng một lần, cùng Idempotency-Key.
    rig.network.emit(true);
    await rig.settle();

    expect(rig.server.calls, [saved.idempotencyKey]);
    final row = await rig.outboxRow(saved.idempotencyKey);
    expect(row.state, OutboxState.done.dbValue);
    expect(await rig.waiting(), 0);
  });

  test('f12_resume_online_sends', () async {
    final rig = await _Rig.open(online: false);
    await rig.coordinator.start();
    final saved = await rig.sellOne();
    await rig.settle();

    // Mạng lên trong lúc app nằm nền mà không có sự kiện: resume vẫn gửi.
    rig.network.setSilently(online: true);
    rig.coordinator.onResume();
    await rig.settle();

    expect(rig.server.callsFor(saved.idempotencyKey), 1);
  });
}
