/// F12 – [NetworkStatus] trên `connectivity_plus`.
///
/// Plugin giữ một EventChannel duy nhất (Connectivity là singleton), nên app
/// chỉ giữ một [ConnectivityNetworkStatus] qua `networkStatusProvider`.
library;

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dt13_pos/core/ports/network_status.dart';
import 'package:dt13_pos/core/utils/app_logger.dart';

/// Đổi `List<ConnectivityResult>` thành `bool` và chỉ phát khi giá trị đổi.
///
/// Khởi đầu coi là offline cho đến khi đọc được trạng thái thật. Nếu lần đọc
/// đầu ra online, stream phát `true` — tức là một lần chuyển false → true,
/// worker được gọi ngay khi mở app có mạng.
final class ConnectivityNetworkStatus implements NetworkStatus {
  ConnectivityNetworkStatus(this._connectivity) {
    _sub = _connectivity.onConnectivityChanged.listen(
      (results) => _set(hasConnection(results)),
      onError: (Object error, StackTrace stackTrace) => AppLogger.e(
        'Không đọc được trạng thái mạng',
        error: error,
        stackTrace: stackTrace,
      ),
    );
    unawaited(_bootstrap());
  }

  final Connectivity _connectivity;
  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  late final StreamSubscription<List<ConnectivityResult>> _sub;

  bool _isOnline = false;

  /// Đã có sự kiện từ plugin thì bỏ kết quả checkConnectivity (cũ hơn).
  bool _gotEvent = false;

  @override
  Stream<bool> get online => _controller.stream;

  @override
  bool get isOnline => _isOnline;

  Future<void> _bootstrap() async {
    try {
      final results = await _connectivity.checkConnectivity();
      if (!_gotEvent) _apply(hasConnection(results));
    } catch (error, stackTrace) {
      // Đọc lỗi thì giữ offline; sự kiện sau của plugin sẽ sửa lại.
      AppLogger.e(
        'Không đọc được trạng thái mạng lúc mở app',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _set(bool value) {
    _gotEvent = true;
    _apply(value);
  }

  void _apply(bool value) {
    if (value == _isOnline) return;
    _isOnline = value;
    if (!_controller.isClosed) _controller.add(value);
  }

  /// Danh sách chỉ có `none` (hoặc rỗng) là mất mạng.
  static bool hasConnection(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  Future<void> dispose() async {
    await _sub.cancel();
    await _controller.close();
  }
}
