/// F11 – hợp đồng đọc/ghi hàng đợi `outbox` cho [OutboxWorker]. Dart thuần.
///
/// Bản cài đặt drift: `DriftOutboxStore` (features/sync/data). Thời gian
/// truyền vào là UTC; bản cài đặt tự đổi sang chuỗi ISO-8601.
library;

import 'package:dt13_pos/core/db/db_values.dart';

/// Một mục outbox đang chờ gửi.
final class OutboxItem {
  const OutboxItem({
    required this.id,
    required this.idempotencyKey,
    required this.payloadJson,
    required this.attemptCount,
  });

  final int id;
  final String idempotencyKey;
  final String payloadJson;

  /// Số lần đã gửi trước lần này.
  final int attemptCount;
}

/// Kết quả một lần gửi, ghi lại vào mục outbox.
final class OutboxResult {
  const OutboxResult({
    required this.state,
    required this.attemptCount,
    required this.nextAttemptAtUtc,
    required this.errorCode,
    required this.updatedAtUtc,
  });

  /// Chỉ là `done`, `failedRetryable` hoặc `failedPermanent`.
  final OutboxState state;
  final int attemptCount;

  /// Chỉ có khi [state] là `failedRetryable`.
  final DateTime? nextAttemptAtUtc;

  /// Null khi `done`.
  final String? errorCode;
  final DateTime updatedAtUtc;
}

abstract interface class OutboxStore {
  /// Đưa các mục `sending` có `updated_at` trước [updatedBeforeUtc] về
  /// `pending` (app chết giữa lúc gửi). Trả số mục đã đưa về.
  Future<int> reclaimStaleSending({
    required DateTime updatedBeforeUtc,
    required DateTime nowUtc,
  });

  /// Đưa các mục `failed_retryable` có `next_attempt_at` ≤ [nowUtc] về
  /// `pending`. Trả số mục đã đưa về.
  Future<int> releaseDueRetries({required DateTime nowUtc});

  /// Tối đa [limit] mục `pending`, xếp theo `created_at` rồi `id` tăng dần.
  Future<List<OutboxItem>> takePending({required int limit});

  /// `pending → sending`. Trả false nếu mục không còn ở `pending`.
  Future<bool> markSending(int id, {required DateTime nowUtc});

  /// `sending → result.state`. Không đụng mục nào khác.
  Future<void> recordResult(int id, OutboxResult result);
}
