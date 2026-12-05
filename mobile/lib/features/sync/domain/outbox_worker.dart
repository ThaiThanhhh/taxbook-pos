/// F11 – gửi hàng đợi outbox lên server. Dart thuần: không Flutter, không
/// Dio, không drift, không import features/sales.
///
/// Chưa tự chạy khi mở app, chưa gắn theo dõi mạng: nơi gọi [OutboxWorker.run]
/// sẽ nối ở bước sau. App chỉ được giữ MỘT [OutboxWorker] (mutex nằm trong
/// đối tượng).
///
/// Trạng thái một mục:
/// `pending → sending → done | failed_retryable | failed_permanent`.
/// Đầu mỗi lượt còn có hai bước đưa về `pending`: mục `sending` treo quá
/// [OutboxWorker.staleSendingAfter], và mục `failed_retryable` đã tới giờ
/// gửi lại. `failed_permanent` không bao giờ được gửi lại.
library;

import 'dart:math';

import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/features/sync/domain/backoff.dart';
import 'package:dt13_pos/features/sync/domain/outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';

/// Phân loại phản hồi HTTP theo quy tắc ghi trong [SyncAck]:
///
/// 1. 2xx → `done`.
/// 2. `retryable: false` → `failed_permanent`.
/// 3. 422, 400, 401, 403, 404, 409 thiếu cờ → `failed_permanent`.
/// 4. 408, 429 thiếu cờ → `failed_retryable`.
/// 5. `retryable: true`, hoặc 5xx thiếu cờ → `failed_retryable`.
OutboxState classifyAck(SyncAck ack) {
  if (ack.statusCode >= 200 && ack.statusCode < 300) {
    return OutboxState.done;
  }
  // Cờ tường minh từ server luôn ưu tiên.
  final r = ack.retryable;
  if (r != null) {
    return r ? OutboxState.failedRetryable : OutboxState.failedPermanent;
  }
  // Thiếu cờ: suy từ mã HTTP.
  const permanentWhenMissingFlag = {400, 401, 403, 404, 409, 422};
  if (permanentWhenMissingFlag.contains(ack.statusCode)) {
    return OutboxState.failedPermanent;
  }
  // 408, 429, 5xx và bất kỳ mã lạ nào → gửi lại sau.
  return OutboxState.failedRetryable;
}

/// Kết quả gửi một mục trong lượt.
final class SyncItemOutcome {
  const SyncItemOutcome({
    required this.outboxId,
    required this.idempotencyKey,
    required this.state,
    required this.attemptCount,
    required this.statusCode,
    required this.errorCode,
    required this.orderId,
    required this.nextAttemptAtUtc,
  });

  final int outboxId;
  final String idempotencyKey;
  final OutboxState state;
  final int attemptCount;

  /// Null khi không có phản hồi HTTP (hết giờ, mất mạng, lỗi lạ).
  final int? statusCode;
  final String? errorCode;

  /// Id đơn phía server khi `done`.
  final String? orderId;
  final DateTime? nextAttemptAtUtc;
}

/// Tổng kết một lần gọi [OutboxWorker.run].
final class SyncRunResult {
  const SyncRunResult({required this.reclaimed, required this.outcomes})
    : skipped = false;

  /// Lượt bị bỏ vì một lượt khác đang chạy; không gửi gì.
  const SyncRunResult.skipped()
    : skipped = true,
      reclaimed = 0,
      outcomes = const [];

  final bool skipped;

  /// Số mục `sending` treo đã đưa về `pending` ở đầu lượt.
  final int reclaimed;

  /// Theo đúng thứ tự đã gửi.
  final List<SyncItemOutcome> outcomes;
}

final class OutboxWorker {
  OutboxWorker({
    required this._store,
    required this._remote,
    required this._clock,
    required this._random,
  });

  /// Số mục tối đa gửi trong một lượt.
  static const int batchLimit = 50;

  /// Mục `sending` có `updated_at` cũ hơn mốc này được coi là treo.
  static const Duration staleSendingAfter = Duration(minutes: 2);

  final OutboxStore _store;
  final SyncRemote _remote;
  final Clock _clock;
  final Random _random;

  bool _running = false;

  /// Chạy một lượt gửi. Nếu lượt trước chưa xong thì trả ngay
  /// [SyncRunResult.skipped] và không gửi gì.
  ///
  /// Lỗi của remote được ghi vào từng mục, không ném ra ngoài. Lỗi DB thì
  /// ném tiếp; mục đang `sending` lúc đó sẽ được lượt sau đưa về `pending`
  /// khi đã treo quá [staleSendingAfter].
  Future<SyncRunResult> run() async {
    // Đặt cờ trước await đầu tiên nên lần gọi chồng luôn thấy cờ.
    if (_running) return const SyncRunResult.skipped();
    _running = true;
    try {
      return await _drain();
    } finally {
      _running = false;
    }
  }

  DateTime _now() => _clock.nowUtc().toUtc();

  Future<SyncRunResult> _drain() async {
    final startedAt = _now();
    final reclaimed = await _store.reclaimStaleSending(
      updatedBeforeUtc: startedAt.subtract(staleSendingAfter),
      nowUtc: startedAt,
    );
    await _store.releaseDueRetries(nowUtc: startedAt);
    final batch = await _store.takePending(limit: batchLimit);

    final outcomes = <SyncItemOutcome>[];
    for (final item in batch) {
      final outcome = await _sendOne(item);
      if (outcome != null) outcomes.add(outcome);
    }
    return SyncRunResult(reclaimed: reclaimed, outcomes: outcomes);
  }

  Future<SyncItemOutcome?> _sendOne(OutboxItem item) async {
    if (!await _store.markSending(item.id, nowUtc: _now())) return null;

    final attempt = item.attemptCount + 1;
    final verdict = await _attempt(item);
    final now = _now();
    final nextAttemptAt = verdict.state == OutboxState.failedRetryable
        ? now.add(retryDelay(attempt, _random))
        : null;

    await _store.recordResult(
      item.id,
      OutboxResult(
        state: verdict.state,
        attemptCount: attempt,
        nextAttemptAtUtc: nextAttemptAt,
        errorCode: verdict.errorCode,
        updatedAtUtc: now,
      ),
    );
    return SyncItemOutcome(
      outboxId: item.id,
      idempotencyKey: item.idempotencyKey,
      state: verdict.state,
      attemptCount: attempt,
      statusCode: verdict.statusCode,
      errorCode: verdict.errorCode,
      orderId: verdict.orderId,
      nextAttemptAtUtc: nextAttemptAt,
    );
  }

  /// Gửi đúng payload và key đã lưu; không sinh key mới.
  Future<_Verdict> _attempt(OutboxItem item) async {
    try {
      final ack = await _remote.send(item.payloadJson, item.idempotencyKey);
      final state = classifyAck(ack);
      return (
        state: state,
        statusCode: ack.statusCode,
        errorCode: state == OutboxState.done ? null : 'http_${ack.statusCode}',
        orderId: state == OutboxState.done ? ack.orderId : null,
      );
    } on SyncTransportException catch (e) {
      return (
        state: OutboxState.failedRetryable,
        statusCode: null,
        errorCode: e.failure.code,
        orderId: null,
      );
    } catch (_) {
      // Lỗi lạ của remote chỉ ảnh hưởng mục này; gửi lại sau theo backoff.
      return (
        state: OutboxState.failedRetryable,
        statusCode: null,
        errorCode: 'unknown',
        orderId: null,
      );
    }
  }
}

typedef _Verdict = ({
  OutboxState state,
  int? statusCode,
  String? errorCode,
  String? orderId,
});
