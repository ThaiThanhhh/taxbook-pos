/// Hợp đồng gửi thao tác ghép nối ngân hàng lên server. Dart thuần.
///
/// Implement cùng interface [SyncRemote] nên dùng chung [OutboxWorker].
/// Điểm khác so với orders remote:
/// - 'match'   → POST   /bank-matches       (tạo mới)
/// - 'unmatch' → DELETE /bank-matches/{id}  (xóa)
/// [opType] được Dio impl đọc từ payload JSON (khoá `"op"`).
library;

import 'package:dt13_pos/features/sync/domain/sync_remote.dart';

/// Giá trị cột `op_type` trong `bank_match_outbox`.
enum BankMatchOp {
  match('match'),
  unmatch('unmatch');

  const BankMatchOp(this.value);
  final String value;

  static BankMatchOp? tryParse(String? raw) =>
      values.where((e) => e.value == raw).firstOrNull;
}

/// [SyncRemote] dành riêng cho bank match. Dio impl đọc `op` từ payload để
/// chọn method HTTP; interface thuần không khác gì [SyncRemote].
///
/// Fake dùng trong test và dev mode (không gọi mạng).
abstract interface class BankMatchRemote implements SyncRemote {}
