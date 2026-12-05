/// Hợp đồng "có đơn mới trong outbox, gửi đi khi có thể". Dart thuần.
///
/// features/sales gọi [SyncTrigger.requestSync] sau khi SaveOrder ghi xong;
/// features/sync nghe và gọi worker. Hai feature không import nhau.
library;

abstract interface class SyncTrigger {
  /// Không chặn, không ném lỗi, không await. Gọi ngoài transaction.
  void requestSync();
}
