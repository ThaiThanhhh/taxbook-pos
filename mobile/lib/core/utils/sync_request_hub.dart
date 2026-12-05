import 'dart:async';

import 'package:dt13_pos/core/ports/sync_trigger.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sync_request_hub.g.dart';

/// Bản [SyncTrigger] dùng chung: biến mỗi lần [requestSync] thành một sự kiện
/// trên [requests]. Không ai nghe (ví dụ trong test widget) thì sự kiện rơi,
/// không lỗi.
final class SyncRequestHub implements SyncTrigger {
  final StreamController<void> _controller = StreamController<void>.broadcast();

  Stream<void> get requests => _controller.stream;

  @override
  void requestSync() {
    if (!_controller.isClosed) _controller.add(null);
  }

  Future<void> close() => _controller.close();
}

/// Một hub cho cả app: sales ghi vào, sync đọc ra.
@Riverpod(keepAlive: true)
SyncRequestHub syncRequestHub(Ref ref) {
  final hub = SyncRequestHub();
  ref.onDispose(() => unawaited(hub.close()));
  return hub;
}
