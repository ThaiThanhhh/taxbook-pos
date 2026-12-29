import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/ports/network_status.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/features/sync/data/drift_bank_match_outbox_store.dart';
import 'package:dt13_pos/features/sync/data/drift_outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/outbox_worker.dart';
import 'package:dt13_pos/features/sync/domain/sync_coordinator.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeClock implements Clock {
  _FakeClock(this.now);

  DateTime now;

  void advance(Duration d) => now = now.add(d);

  @override
  DateTime nowUtc() => now;
}

final class _FakeNetwork implements NetworkStatus {
  _FakeNetwork({required this._online});

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  bool _online;

  void emit(bool value) {
    _online = value;
    _controller.add(value);
  }

  Future<void> close() => _controller.close();

  @override
  bool get isOnline => _online;

  @override
  Stream<bool> get online => _controller.stream;
}

/// Remote giả: ghi mọi lần gửi, trả 201 cho key mới.
final class _FakeServer implements SyncRemote {
  final List<String> calls = [];

  int callsFor(String key) => calls.where((k) => k == key).length;

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async {
    calls.add(idempotencyKey);
    return const SyncAck(statusCode: 201);
  }
}

DateTime _t0() => DateTime.utc(2026, 12, 21, 3);

const _bankPayload =
    '{"op":"match","id":"txn-1","amount_vnd":50000,"note":"Tiền mặt"}';

BankMatchOutboxCompanion _entry(
  String key, {
  String op = 'match',
  String payload = _bankPayload,
}) => BankMatchOutboxCompanion.insert(
  idempotencyKey: key,
  opType: op,
  payloadJson: payload,
  // state bị insertBankMatchOutboxEntry ghi đè thành pending; giá trị này
  // chỉ để thỏa required param của generated insert constructor.
  state: OutboxState.pending.dbValue,
  createdAt: outboxIso(_t0()),
  updatedAt: outboxIso(_t0()),
);

void main() {
  late AppDatabase db;
  late DriftBankMatchOutboxStore store;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.open();
    addTearDown(db.close);
    store = DriftBankMatchOutboxStore(db);
  });

  Future<BankMatchOutboxRow> row(String key) => (db.select(
    db.bankMatchOutbox,
  )..where((t) => t.idempotencyKey.equals(key))).getSingle();

  test(
    'v6 preserves an existing Ledger v4 action and adds F20 columns',
    () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('CREATE TABLE orders (id TEXT PRIMARY KEY)');
            raw.execute('''
            CREATE TABLE bank_match_outbox (
              idempotency_key TEXT PRIMARY KEY, line_id TEXT NOT NULL,
              payload_json TEXT NOT NULL, state TEXT NOT NULL,
              created_at TEXT NOT NULL, last_error_code TEXT
            )
          ''');
            raw.execute(
              "INSERT INTO bank_match_outbox VALUES ('queued-key', 'line', '{}', 'PENDING', '2026-12-20', NULL)",
            );
            raw.execute('PRAGMA user_version = 4');
          },
        ),
      );
      addTearDown(db.close);
      await db.open();
      final action = await db
          .customSelect('SELECT * FROM ledger_bank_match_outbox')
          .getSingle();
      expect(action.read<String>('idempotency_key'), 'queued-key');
      expect(action.read<String>('state'), 'PENDING');
      expect(await db.select(db.bankMatchOutbox).get(), isEmpty);
      final columns = await db.customSelect('PRAGMA table_info(orders)').get();
      expect(
        columns.map((c) => c.read<String>('name')),
        containsAll(['cancel_reason', 'cancel_note', 'cancelled_at']),
      );
    },
  );

  test('v6 preserves the existing main v5 Sync queue rows', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute(
            'CREATE TABLE orders (cancel_reason TEXT, cancel_note TEXT, cancelled_at TEXT)',
          );
          raw.execute('''
            CREATE TABLE bank_match_outbox (
              id INTEGER PRIMARY KEY, idempotency_key TEXT NOT NULL,
              state TEXT NOT NULL, created_at TEXT NOT NULL
            )
          ''');
          raw.execute(
            "INSERT INTO bank_match_outbox VALUES (3, 'sync-key', 'pending', '2026-12-20')",
          );
          raw.execute('PRAGMA user_version = 5');
        },
      ),
    );
    addTearDown(db.close);
    await db.open();
    final action = await db
        .customSelect('SELECT * FROM bank_match_outbox')
        .getSingle();
    expect(action.read<int>('id'), 3);
    expect(action.read<String>('idempotency_key'), 'sync-key');
    expect(action.read<String>('state'), 'pending');
    expect(
      await db.customSelect('SELECT * FROM ledger_bank_match_outbox').get(),
      isEmpty,
    );
  });

  group('schema v6 · bảng bank_match_outbox', () {
    test('migrate từ user_version 4 tạo bảng với đúng cột', () async {
      final legacy = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute(
              'CREATE TABLE orders (cancel_reason TEXT, cancel_note TEXT, cancelled_at TEXT)',
            );
            raw.execute('PRAGMA user_version = 4');
          },
        ),
      );
      await legacy.open();
      addTearDown(legacy.close);

      final version = await legacy
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(version.read<int>('user_version'), db.schemaVersion);
      final columns = await legacy
          .customSelect('PRAGMA table_info(bank_match_outbox)')
          .get();
      expect(
        columns.map((c) => c.read<String>('name')),
        containsAll([
          'id',
          'idempotency_key',
          'op_type',
          'payload_json',
          'state',
          'attempt_count',
          'next_attempt_at',
          'last_error_code',
          'created_at',
          'updated_at',
        ]),
      );
    });

    test('chặn op_type ngoài match/unmatch', () async {
      expect(
        () => db.insertBankMatchOutboxEntry(_entry('k-bad', op: 'delete')),
        throwsA(isA<InvalidDbValueException>()),
      );
    });

    test('ghi mới luôn ở state pending', () async {
      await db.insertBankMatchOutboxEntry(_entry('k-1'));
      final r = await row('k-1');
      expect(r.state, OutboxState.pending.dbValue);
      expect(r.opType, 'match');
      expect(r.attemptCount, 0);
    });
  });

  group('DriftBankMatchOutboxStore · state machine', () {
    test('markSending chỉ thắng khi đang pending', () async {
      final id = await db.insertBankMatchOutboxEntry(_entry('k-2'));
      expect(await store.markSending(id, nowUtc: _t0()), isTrue);
      // Đã sending → lần thứ hai không thắng nữa.
      expect(await store.markSending(id, nowUtc: _t0()), isFalse);
    });

    test('recordResult done ghi attempt + xóa next_attempt_at', () async {
      final id = await db.insertBankMatchOutboxEntry(_entry('k-3'));
      await store.markSending(id, nowUtc: _t0());
      await store.recordResult(
        id,
        OutboxResult(
          state: OutboxState.done,
          attemptCount: 1,
          nextAttemptAtUtc: null,
          errorCode: null,
          updatedAtUtc: _t0(),
        ),
      );
      final r = await row('k-3');
      expect(r.state, OutboxState.done.dbValue);
      expect(r.attemptCount, 1);
      expect(r.nextAttemptAt, isNull);
    });

    test(
      'failed_retryable chờ đúng next_attempt_at rồi mới chạy lại',
      () async {
        final id = await db.insertBankMatchOutboxEntry(_entry('k-4'));
        await store.markSending(id, nowUtc: _t0());
        await store.recordResult(
          id,
          OutboxResult(
            state: OutboxState.failedRetryable,
            attemptCount: 1,
            nextAttemptAtUtc: _t0().add(const Duration(minutes: 5)),
            errorCode: 'network',
            updatedAtUtc: _t0(),
          ),
        );

        final early = await store.releaseDueRetries(nowUtc: _t0());
        expect(early, 0);
        final takenEarly = await store.takePending(limit: 10);
        expect(takenEarly, isEmpty);

        final due = await store.releaseDueRetries(
          nowUtc: _t0().add(const Duration(minutes: 6)),
        );
        expect(due, 1);
        final batch = await store.takePending(limit: 10);
        expect(batch.single.idempotencyKey, 'k-4');
        expect(batch.single.payloadJson, _bankPayload);
        expect(batch.single.attemptCount, 1);
      },
    );

    test('reclaim sending treo đưa về pending', () async {
      final id = await db.insertBankMatchOutboxEntry(_entry('k-5'));
      await db.customUpdate(
        'UPDATE bank_match_outbox SET state = ?, updated_at = ? '
        'WHERE idempotency_key = ?',
        variables: [
          Variable<String>(OutboxState.sending.dbValue),
          Variable<String>(
            outboxIso(_t0().subtract(const Duration(minutes: 3))),
          ),
          const Variable<String>('k-5'),
        ],
        updates: {db.bankMatchOutbox},
      );

      final reclaimed = await store.reclaimStaleSending(
        updatedBeforeUtc: _t0(),
        nowUtc: _t0(),
      );
      expect(reclaimed, 1);
      final r = await row('k-5');
      expect(r.state, OutboxState.pending.dbValue);
      expect(r.lastErrorCode, 'stale_sending');
      expect(id, greaterThan(0));
    });

    test('recordResult với state pending bị từ chối', () async {
      final id = await db.insertBankMatchOutboxEntry(_entry('k-6'));
      expect(
        () => store.recordResult(
          id,
          OutboxResult(
            state: OutboxState.pending,
            attemptCount: 1,
            nextAttemptAtUtc: null,
            errorCode: null,
            updatedAtUtc: _t0(),
          ),
        ),
        throwsA(isA<InvalidDbValueException>()),
      );
    });
  });

  group('coordinator · hai worker song song', () {
    test('bank match và orders cùng được gửi, key giữ nguyên', () async {
      final clock = _FakeClock(_t0());
      final network = _FakeNetwork(online: true);
      final hub = SyncRequestHub();
      final bankServer = _FakeServer();
      final orderServer = _FakeServer();

      final bankWorker = OutboxWorker(
        store: DriftBankMatchOutboxStore(db),
        remote: bankServer,
        clock: clock,
        random: Random(7),
      );
      final orderWorker = OutboxWorker(
        store: DriftOutboxStore(db),
        remote: orderServer,
        clock: clock,
        random: Random(7),
      );
      final coordinator = SyncCoordinator(
        worker: orderWorker,
        store: DriftOutboxStore(db),
        bankMatchWorker: bankWorker,
        bankMatchStore: DriftBankMatchOutboxStore(db),
        network: network,
        clock: clock,
        saveRequests: hub.requests,
        onError: (error, stackTrace) => fail('Lỗi không mong đợi: $error'),
      );
      addTearDown(() async {
        await coordinator.dispose();
        await network.close();
        await hub.close();
      });

      await db.insertBankMatchOutboxEntry(_entry('bank-key-1', op: 'unmatch'));
      await db.insertOutboxEntry(
        OutboxCompanion.insert(
          idempotencyKey: 'order-key-1',
          payloadJson: '{"id":"order-1"}',
          state: OutboxState.pending.dbValue,
          createdAt: outboxIso(_t0()),
          updatedAt: outboxIso(_t0()),
        ),
      );

      await coordinator.start();
      await pumpEventQueue();
      await coordinator.idle;
      await pumpEventQueue();

      expect(bankServer.calls, ['bank-key-1']);
      expect(orderServer.calls, ['order-key-1']);
      expect((await row('bank-key-1')).state, OutboxState.done.dbValue);
    });

    test('offline: bank match giữ pending, không gọi send', () async {
      final clock = _FakeClock(_t0());
      final network = _FakeNetwork(online: false);
      final hub = SyncRequestHub();
      final bankServer = _FakeServer();

      final bankWorker = OutboxWorker(
        store: DriftBankMatchOutboxStore(db),
        remote: bankServer,
        clock: clock,
        random: Random(7),
      );
      final coordinator = SyncCoordinator(
        worker: OutboxWorker(
          store: DriftOutboxStore(db),
          remote: _FakeServer(),
          clock: clock,
          random: Random(7),
        ),
        store: DriftOutboxStore(db),
        bankMatchWorker: bankWorker,
        bankMatchStore: DriftBankMatchOutboxStore(db),
        network: network,
        clock: clock,
        saveRequests: hub.requests,
      );
      addTearDown(() async {
        await coordinator.dispose();
        await network.close();
        await hub.close();
      });

      await db.insertBankMatchOutboxEntry(_entry('bank-key-2'));
      await coordinator.start();
      await pumpEventQueue();
      await coordinator.idle;

      expect(bankServer.calls, isEmpty);
      final r = await row('bank-key-2');
      expect(r.state, OutboxState.pending.dbValue);
      expect(r.attemptCount, 0);

      // Mạng lên lại: gửi đúng một lần với key cũ.
      network.emit(true);
      await pumpEventQueue();
      await coordinator.idle;
      await pumpEventQueue();

      expect(bankServer.callsFor('bank-key-2'), 1);
      expect((await row('bank-key-2')).state, OutboxState.done.dbValue);
    });
  });
}
