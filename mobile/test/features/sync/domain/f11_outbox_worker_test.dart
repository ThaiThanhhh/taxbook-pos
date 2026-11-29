import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/features/sync/data/drift_outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/backoff.dart';
import 'package:dt13_pos/features/sync/domain/outbox_worker.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';
import 'package:flutter_test/flutter_test.dart';

/// Đồng hồ chỉnh tay; "nhảy giờ" bằng [advance], không sleep.
final class _FakeClock implements Clock {
  _FakeClock(this.now);

  DateTime now;

  void advance(Duration d) => now = now.add(d);

  @override
  DateTime nowUtc() => now;
}

/// Kịch bản trả lời cho từng lần gửi của một key.
sealed class _Reply {
  const _Reply();
}

/// Server xử lý như thật: key mới → tạo đơn (201), key đã có → 200.
final class _Accept extends _Reply {
  const _Accept();
}

final class _Status extends _Reply {
  const _Status(this.statusCode, {this.retryable});

  final int statusCode;
  final bool? retryable;
}

final class _Transport extends _Reply {
  const _Transport(this.failure);

  final SyncTransportFailure failure;
}

/// Server giả theo Idempotency-Key.
final class _FakeServer implements SyncRemote {
  /// Kịch bản theo key; hết kịch bản (hoặc key không có) thì [_Accept].
  final Map<String, List<_Reply>> script = {};

  /// Key → id đơn phía server.
  final Map<String, String> created = {};

  /// Mọi lần gọi send, theo thứ tự.
  final List<({String key, String payload})> calls = [];

  /// Nếu có, mỗi lần send đứng chờ cổng này.
  Completer<void>? gate;

  int get sendCount => calls.length;

  int createCount = 0;

  void reply(String key, List<_Reply> replies) => script[key] = [...replies];

  /// Đơn đã nằm trên server từ trước (ví dụ app chết sau khi gửi xong).
  void preCreate(String key) {
    createCount++;
    created[key] = 'srv-$createCount';
  }

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async {
    calls.add((key: idempotencyKey, payload: payload));
    final pending = gate;
    if (pending != null) await pending.future;

    final queue = script[idempotencyKey];
    final next = (queue == null || queue.isEmpty)
        ? const _Accept()
        : queue.removeAt(0);
    switch (next) {
      case _Transport(:final failure):
        throw SyncTransportException(failure);
      case _Status(:final statusCode, :final retryable):
        return SyncAck(statusCode: statusCode, retryable: retryable);
      case _Accept():
        final existing = created[idempotencyKey];
        if (existing != null) {
          return SyncAck(statusCode: 200, orderId: existing);
        }
        preCreate(idempotencyKey);
        return SyncAck(
          statusCode: 201,
          orderId: created[idempotencyKey],
        );
    }
  }
}

/// Random luôn trả cùng một số, để chặn đúng biên jitter.
final class _FixedRandom implements Random {
  _FixedRandom(this.value);

  final int value;

  @override
  int nextInt(int max) => value;

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}

/// 10:00 giờ Việt Nam ngày 24/11/2026.
DateTime _t0() => DateTime.utc(2026, 11, 24, 3);

String _key(int n) =>
    '019ab000-0000-7000-8000-${n.toString().padLeft(12, '0')}';

String _payload(int n) => '{"temp_number":"A1-261124-${'$n'.padLeft(4, '0')}"}';

Future<AppDatabase> _openDb() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.open();
  return db;
}

/// Ghi thẳng một mục outbox; trả id tự tăng.
Future<int> _seed(
  AppDatabase db,
  int n, {
  DateTime? createdAt,
  DateTime? updatedAt,
  OutboxState state = OutboxState.pending,
}) {
  final created = outboxIso(createdAt ?? _t0());
  return db.insertOutboxEntry(
    OutboxCompanion.insert(
      idempotencyKey: _key(n),
      payloadJson: _payload(n),
      state: state.dbValue,
      createdAt: created,
      updatedAt: updatedAt == null ? created : outboxIso(updatedAt),
    ),
  );
}

Future<OutboxRow> _row(AppDatabase db, int n) => (db.select(
  db.outbox,
)..where((o) => o.idempotencyKey.equals(_key(n)))).getSingle();

Future<List<OutboxRow>> _all(AppDatabase db) => db.select(db.outbox).get();

OutboxWorker _worker(
  AppDatabase db,
  _FakeServer server,
  Clock clock, {
  Random? random,
}) => OutboxWorker(
  store: DriftOutboxStore(db),
  remote: server,
  clock: clock,
  random: random ?? Random(11),
);

void main() {
  group('backoff', () {
    test('f11_backoff_base_milestones', () {
      expect(baseBackoff(1), const Duration(seconds: 2));
      expect(baseBackoff(2), const Duration(seconds: 4));
      expect(baseBackoff(3), const Duration(seconds: 8));
      expect(baseBackoff(9), const Duration(seconds: 300));
    });

    test('f11_backoff_jitter_in_range', () {
      final random = Random(7);
      for (final attempt in [1, 2, 3, 9]) {
        final base = baseBackoff(attempt);
        for (var i = 0; i < 200; i++) {
          final delay = retryDelay(attempt, random);
          expect(delay, greaterThanOrEqualTo(base));
          expect(
            delay,
            lessThanOrEqualTo(base + const Duration(milliseconds: 999)),
          );
        }
      }
      // Hai biên của jitter lấy từ Random tiêm vào.
      expect(retryDelay(1, _FixedRandom(0)), const Duration(seconds: 2));
      expect(
        retryDelay(1, _FixedRandom(999)),
        const Duration(seconds: 2, milliseconds: 999),
      );
    });

    test('f11_backoff_rejects_attempt_zero', () {
      expect(() => baseBackoff(0), throwsArgumentError);
    });
  });

  group('classifyAck', () {
    test('f11_classify', () {
      // 1. 2xx → done, cờ bị bỏ qua.
      expect(
        classifyAck(const SyncAck(statusCode: 200)),
        OutboxState.done,
      );
      expect(
        classifyAck(const SyncAck(statusCode: 201, retryable: true)),
        OutboxState.done,
      );
      expect(
        classifyAck(const SyncAck(statusCode: 204)),
        OutboxState.done,
      );

      // 2. retryable: false tường minh → permanent (bất kể mã).
      expect(
        classifyAck(const SyncAck(statusCode: 409, retryable: false)),
        OutboxState.failedPermanent,
      );
      expect(
        classifyAck(const SyncAck(statusCode: 500, retryable: false)),
        OutboxState.failedPermanent,
      );

      // 3. retryable: true tường minh → retryable.
      expect(
        classifyAck(const SyncAck(statusCode: 422, retryable: true)),
        OutboxState.failedRetryable,
      );
      expect(
        classifyAck(const SyncAck(statusCode: 500, retryable: true)),
        OutboxState.failedRetryable,
      );

      // 4. Thiếu cờ: 400, 401, 403, 404, 409, 422 → permanent (lỗi phía client).
      for (final code in [400, 401, 403, 404, 409, 422]) {
        expect(
          classifyAck(SyncAck(statusCode: code)),
          OutboxState.failedPermanent,
          reason: 'HTTP $code thiếu cờ',
        );
      }

      // 5. Thiếu cờ: 408, 429 → retryable (timeout, rate-limit).
      expect(
        classifyAck(const SyncAck(statusCode: 408)),
        OutboxState.failedRetryable,
        reason: 'HTTP 408 thiếu cờ',
      );
      expect(
        classifyAck(const SyncAck(statusCode: 429)),
        OutboxState.failedRetryable,
        reason: 'HTTP 429 thiếu cờ',
      );

      // 6. Thiếu cờ: 5xx → retryable.
      expect(
        classifyAck(const SyncAck(statusCode: 500)),
        OutboxState.failedRetryable,
        reason: 'HTTP 500 thiếu cờ',
      );
      expect(
        classifyAck(const SyncAck(statusCode: 503)),
        OutboxState.failedRetryable,
        reason: 'HTTP 503 thiếu cờ',
      );
    });

    test('f11_classify_400_missing_flag_is_permanent', () {
      // 400 Bad Request không có cờ: data phía client sai, gửi lại vô nghĩa.
      expect(
        classifyAck(const SyncAck(statusCode: 400)),
        OutboxState.failedPermanent,
      );
    });

    test('f11_classify_429_missing_flag_is_retryable', () {
      // 429 Too Many Requests không có cờ: rate-limit, nên gửi lại sau.
      expect(
        classifyAck(const SyncAck(statusCode: 429)),
        OutboxState.failedRetryable,
      );
    });
  });

  test('f11_timeout', () async {
    final db = await _openDb();
    final clock = _FakeClock(_t0());
    final server = _FakeServer()
      ..reply(_key(1), [const _Transport(SyncTransportFailure.timeout)]);
    await _seed(db, 1);

    final result = await _worker(db, server, clock).run();

    final row = await _row(db, 1);
    expect(row.state, OutboxState.failedRetryable.dbValue);
    expect(row.attemptCount, 1);
    expect(row.lastErrorCode, 'timeout');
    final next = DateTime.parse(row.nextAttemptAt!);
    final earliest = _t0().add(const Duration(seconds: 2));
    expect(next.isBefore(earliest), isFalse);
    expect(
      next.isAfter(earliest.add(const Duration(milliseconds: 999))),
      isFalse,
    );
    expect(result.outcomes.single.statusCode, isNull);
  });

  test('f11_connection_lost_is_retryable', () async {
    final db = await _openDb();
    final server = _FakeServer()
      ..reply(_key(1), [const _Transport(SyncTransportFailure.connection)]);
    await _seed(db, 1);

    await _worker(db, server, _FakeClock(_t0())).run();

    final row = await _row(db, 1);
    expect(row.state, OutboxState.failedRetryable.dbValue);
    expect(row.lastErrorCode, 'network');
  });

  test('f11_500_then_ok', () async {
    final db = await _openDb();
    final clock = _FakeClock(_t0());
    final server = _FakeServer()
      ..reply(_key(1), [const _Status(500), const _Status(200)]);
    await _seed(db, 1);
    final worker = _worker(db, server, clock);

    await worker.run();
    var row = await _row(db, 1);
    expect(row.state, OutboxState.failedRetryable.dbValue);
    expect(row.lastErrorCode, 'http_500');

    // Chưa tới giờ gửi lại: lượt này không gửi.
    await worker.run();
    expect(server.sendCount, 1);

    clock.advance(const Duration(seconds: 3));
    await worker.run();

    row = await _row(db, 1);
    expect(row.state, OutboxState.done.dbValue);
    expect(row.attemptCount, 2);
    expect(row.nextAttemptAt, isNull);
    expect(row.lastErrorCode, isNull);
    // Cùng key, cùng payload; không thêm dòng outbox.
    expect(server.calls.map((c) => c.key), [_key(1), _key(1)]);
    expect(server.calls.map((c) => c.payload), [_payload(1), _payload(1)]);
    expect(await _all(db), hasLength(1));
  });

  test('f11_duplicate_200', () async {
    final db = await _openDb();
    final server = _FakeServer()..preCreate(_key(1));
    await _seed(db, 1);

    final result = await _worker(db, server, _FakeClock(_t0())).run();

    expect((await _row(db, 1)).state, OutboxState.done.dbValue);
    expect(result.outcomes.single.statusCode, 200);
    expect(result.outcomes.single.orderId, 'srv-1');
    expect(server.createCount, 1);
  });

  test('f11_one_bad', () async {
    final db = await _openDb();
    final server = _FakeServer()
      ..reply(_key(2), [const _Status(422, retryable: false)]);
    for (final n in [1, 2, 3]) {
      await _seed(db, n);
    }

    final result = await _worker(db, server, _FakeClock(_t0())).run();

    expect(server.calls.map((c) => c.key), [_key(1), _key(2), _key(3)]);
    expect((await _row(db, 1)).state, OutboxState.done.dbValue);
    final bad = await _row(db, 2);
    expect(bad.state, OutboxState.failedPermanent.dbValue);
    expect(bad.lastErrorCode, 'http_422');
    expect(bad.nextAttemptAt, isNull);
    expect((await _row(db, 3)).state, OutboxState.done.dbValue);
    expect(result.outcomes.map((o) => o.state), [
      OutboxState.done,
      OutboxState.failedPermanent,
      OutboxState.done,
    ]);
  });

  test('f11_remote_crash_only_hits_one_item', () async {
    final db = await _openDb();
    final server = _ThrowingOnKey(_key(1));
    await _seed(db, 1);
    await _seed(db, 2);

    await OutboxWorker(
      store: DriftOutboxStore(db),
      remote: server,
      clock: _FakeClock(_t0()),
      random: Random(1),
    ).run();

    final crashed = await _row(db, 1);
    expect(crashed.state, OutboxState.failedRetryable.dbValue);
    expect(crashed.lastErrorCode, 'unknown');
    expect((await _row(db, 2)).state, OutboxState.done.dbValue);
  });

  test('f11_fifo', () async {
    final db = await _openDb();
    final server = _FakeServer();
    final t = _t0();
    // Thứ tự chèn (id) cố ý khác thứ tự created_at.
    await _seed(db, 1, createdAt: t.add(const Duration(minutes: 5)));
    await _seed(db, 2, createdAt: t);
    await _seed(db, 3, createdAt: t.add(const Duration(minutes: 1)));
    await _seed(db, 4, createdAt: t);
    await _seed(db, 5, createdAt: t.add(const Duration(minutes: 1)));

    await _worker(
      db,
      server,
      _FakeClock(t.add(const Duration(hours: 1))),
    ).run();

    // created_at trước; cùng giờ thì id tăng dần.
    expect(server.calls.map((c) => c.key), [
      _key(2),
      _key(4),
      _key(3),
      _key(5),
      _key(1),
    ]);
  });

  test('f11_cap_50', () async {
    final db = await _openDb();
    final server = _FakeServer();
    for (var n = 1; n <= 51; n++) {
      await _seed(db, n);
    }

    final result = await _worker(db, server, _FakeClock(_t0())).run();

    expect(server.sendCount, 50);
    expect(result.outcomes, hasLength(50));
    final rows = await _all(db);
    expect(
      rows.where((r) => r.state == OutboxState.done.dbValue),
      hasLength(50),
    );
    final left = rows.where((r) => r.state == OutboxState.pending.dbValue);
    expect(left.map((r) => r.idempotencyKey), [_key(51)]);
  });

  test('f11_mutex', () async {
    final db = await _openDb();
    final server = _FakeServer()..gate = Completer<void>();
    await _seed(db, 1);
    final worker = _worker(db, server, _FakeClock(_t0()));

    final first = worker.run();
    // Chờ cho lượt đầu thật sự vào tới send.
    while (server.sendCount == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    final second = await worker.run();

    expect(second.skipped, isTrue);
    expect(second.outcomes, isEmpty);
    server.gate!.complete();
    final done = await first;

    expect(done.skipped, isFalse);
    expect(server.sendCount, 1);
    expect((await _row(db, 1)).state, OutboxState.done.dbValue);

    // Mutex nhả sau khi xong: lượt mới chạy được.
    server.gate = null;
    expect((await worker.run()).skipped, isFalse);
  });

  test('f11_stale', () async {
    final db = await _openDb();
    final clock = _FakeClock(_t0());
    // App chết giữa lúc gửi: mục kẹt ở sending từ t0.
    await _seed(db, 1, state: OutboxState.sending, updatedAt: _t0());
    final server = _FakeServer();
    final worker = _worker(db, server, clock);

    // Mới kẹt 1 phút: chưa coi là treo, không gửi.
    clock.advance(const Duration(minutes: 1));
    final early = await worker.run();
    expect(early.reclaimed, 0);
    expect(server.sendCount, 0);
    expect((await _row(db, 1)).state, OutboxState.sending.dbValue);

    // Nhảy lên 3 phút sau t0.
    clock.now = _t0().add(const Duration(minutes: 3));
    final result = await worker.run();

    expect(result.reclaimed, 1);
    expect(server.calls.map((c) => c.key), [_key(1)]);
    final row = await _row(db, 1);
    expect(row.state, OutboxState.done.dbValue);
    expect(row.attemptCount, 1);
  });

  test('f11_permanent_no_retry', () async {
    final db = await _openDb();
    final clock = _FakeClock(_t0());
    final server = _FakeServer()
    ..reply(_key(1), [const _Status(400)]);
    await _seed(db, 1);
    final worker = _worker(db, server, clock);

    await worker.run();
    expect((await _row(db, 1)).state, OutboxState.failedPermanent.dbValue);

    clock.advance(const Duration(hours: 1));
    final later = await worker.run();

    expect(later.outcomes, isEmpty);
    expect(server.sendCount, 1);
    final row = await _row(db, 1);
    expect(row.state, OutboxState.failedPermanent.dbValue);
    expect(row.attemptCount, 1);
  });

  test('f11_done_not_resent', () async {
    final db = await _openDb();
    final clock = _FakeClock(_t0());
    final server = _FakeServer();
    await _seed(db, 1);
    final worker = _worker(db, server, clock);

    await worker.run();
    clock.advance(const Duration(hours: 1));
    await worker.run();

    expect(server.sendCount, 1);
    expect(server.createCount, 1);
  });

  test('f11_400_no_flag_is_permanent', () async {
    // 400 thiếu cờ: data phía client sai, không gửi lại.
    final db = await _openDb();
    final clock = _FakeClock(_t0());
    final server = _FakeServer()..reply(_key(1), [const _Status(400)]);
    await _seed(db, 1);
    final worker = _worker(db, server, clock);

    await worker.run();

    final row = await _row(db, 1);
    expect(row.state, OutboxState.failedPermanent.dbValue);
    expect(row.lastErrorCode, 'http_400');
    expect(row.nextAttemptAt, isNull);

    clock.advance(const Duration(hours: 1));
    await worker.run();
    expect(server.sendCount, 1, reason: 'không gửi lại sau permanent');
  });

  test('f11_429_no_flag_is_retryable', () async {
    // 429 thiếu cờ: rate-limit, gửi lại theo backoff.
    final db = await _openDb();
    final clock = _FakeClock(_t0());
    final server = _FakeServer()
      ..reply(_key(1), [const _Status(429), const _Status(200)]);
    await _seed(db, 1);
    final worker = _worker(db, server, clock);

    await worker.run();
    var row = await _row(db, 1);
    expect(row.state, OutboxState.failedRetryable.dbValue);
    expect(row.lastErrorCode, 'http_429');
    expect(row.nextAttemptAt, isNotNull);

    clock.advance(const Duration(seconds: 3));
    await worker.run();

    row = await _row(db, 1);
    expect(row.state, OutboxState.done.dbValue);
    expect(row.attemptCount, 2);
    expect(server.sendCount, 2);
  });

  test('f11_domain_is_pure_dart', () {
    final dir = Directory('lib/features/sync/domain');
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);

    final importRe = RegExp(
      r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final uri in importRe.allMatches(source).map((m) => m.group(1)!)) {
        final why = '${file.path}: $uri';
        expect(uri, isNot(startsWith('package:flutter')), reason: why);
        expect(uri, isNot(startsWith('package:drift')), reason: why);
        expect(uri, isNot(contains('dio')), reason: why);
        expect(uri, isNot(contains('workmanager')), reason: why);
        expect(uri, isNot(contains('connectivity')), reason: why);
        expect(uri, isNot(startsWith('dart:io')), reason: why);
        expect(uri, isNot(startsWith('dart:ui')), reason: why);
        if (uri.contains('/features/')) {
          expect(
            uri,
            startsWith('package:dt13_pos/features/sync/domain/'),
            reason: why,
          );
        }
      }
      expect(source, isNot(contains('DateTime.now')), reason: file.path);
      expect(source, isNot(contains('Future.delayed')), reason: file.path);
    }
  });
}

/// Remote ném lỗi lạ (không phải lỗi truyền) cho đúng một key.
final class _ThrowingOnKey implements SyncRemote {
  _ThrowingOnKey(this.badKey);

  final String badKey;

  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async {
    if (idempotencyKey == badKey) throw const FormatException('bad body');
    return const SyncAck(statusCode: 201, retryable: false, orderId: 'srv');
  }
}
