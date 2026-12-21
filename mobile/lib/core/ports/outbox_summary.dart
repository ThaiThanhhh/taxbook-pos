/// Số đơn trong outbox theo nhóm, cho banner màn bán. Dart thuần.
library;

final class OutboxSummary {
  const OutboxSummary({required this.waiting, required this.needsReview});

  static const OutboxSummary empty = OutboxSummary(waiting: 0, needsReview: 0);

  /// N = pending + sending + failed_retryable: còn chờ gửi hoặc sẽ gửi lại.
  final int waiting;

  /// P = failed_permanent: server từ chối, người bán cần xem.
  final int needsReview;

  @override
  bool operator ==(Object other) =>
      other is OutboxSummary &&
      other.waiting == waiting &&
      other.needsReview == needsReview;

  @override
  int get hashCode => Object.hash(waiting, needsReview);

  @override
  String toString() =>
      'OutboxSummary(waiting: $waiting, needsReview: $needsReview)';
}
