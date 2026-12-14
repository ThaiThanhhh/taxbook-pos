/// F11 – thời gian chờ trước lần gửi lại. Dart thuần, không hẹn giờ thật.
library;

import 'dart:math';

/// Mức chờ tối đa: từ attempt 9 trở đi.
const Duration kMaxBackoff = Duration(seconds: 300);

/// Jitter cộng thêm tối đa (mili-giây), lấy đều trong 0..999.
const int kMaxJitterMs = 999;

/// Mức chờ gốc theo số lần đã gửi [attempt] (bắt đầu từ 1):
/// 1 → 2s, 2 → 4s, 3 → 8s, …, 8 → 256s, từ 9 trở đi → 300s.
Duration baseBackoff(int attempt) {
  if (attempt < 1) {
    throw ArgumentError.value(attempt, 'attempt', 'phải từ 1 trở lên');
  }
  if (attempt >= 9) return kMaxBackoff;
  return Duration(seconds: 1 << attempt);
}

/// [baseBackoff] cộng jitter 0..999 ms lấy từ [random] tiêm vào.
Duration retryDelay(int attempt, Random random) =>
    baseBackoff(attempt) +
    Duration(milliseconds: random.nextInt(kMaxJitterMs + 1));
