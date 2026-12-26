/// F12 – gắn [OutboxWorker] vào đời sống app. Dart thuần: không Flutter,
/// không drift, không Dio. Không workmanager: chỉ chạy khi app đang mở.
///
/// Ba nguồn gọi worker:
/// 1. Mạng chuyển `false → true` ([NetworkStatus.online]).
/// 2. App quay lại foreground ([onResume]).
/// 3. SaveOrder lưu xong ([saveRequests], phát từ `SyncTrigger`).
///
/// Trước lượt đầu sau khi mở DB, [start] đưa mục `sending` cũ hơn
/// [OutboxWorker.staleSendingAfter] về `pending`. [onResume] làm lại bước
/// này (kể cả khi offline) rồi mới gọi worker nếu có mạng.
///
/// Chống chạy kép có hai lớp:
/// - Ở đây: đang có lượt thì chỉ ghi nhớ "chạy thêm một lượt" ([_again]),
///   không mở lượt song song. Đơn lưu giữa chừng vẫn được lượt sau nhặt.
/// - Mutex của [OutboxWorker] (F11) vẫn chặn nếu ai gọi `run()` trực tiếp.
library;

import 'dart:async';

import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/ports/network_status.dart';
import 'package:dt13_pos/features/sync/domain/outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/outbox_worker.dart';

/// Nhận lỗi DB/lỗi lạ của worker để log; không bao giờ ném ra UI.
typedef SyncErrorHandler = void Function(Object error, StackTrace stackTrace);

final class SyncCoordinator {
  SyncCoordinator({
    required OutboxWorker worker,
    required OutboxStore store,
    required this._network,
    required this._clock,
    required this._saveRequests,
    Future<void> Function()? replayAuxiliary,
    OutboxWorker? bankMatchWorker,
    OutboxStore? bankMatchStore,
    this._onError,
  }) : _replayAuxiliary = replayAuxiliary,
       _workers = [?bankMatchWorker, worker],
       _stores = [?bankMatchStore, store];

  /// Bank match đứng trước để thao tác ghép nối đến server trước đơn mới
  /// cùng lúc lên mạng; thứ tự giữa hai worker không ảnh hưởng tính đúng.
  final List<OutboxWorker> _workers;
  final List<OutboxStore> _stores;
  final NetworkStatus _network;
  final Clock _clock;
  final Stream<void> _saveRequests;
  final Future<void> Function()? _replayAuxiliary;
  final SyncErrorHandler? _onError;

  final List<StreamSubscription<Object?>> _subs = [];

  Future<void>? _started;
  Future<void>? _inFlight;
  bool _again = false;
  bool _lastOnline = false;
  bool _disposed = false;

  /// Số lượt `worker.run()` đã gọi (mỗi worker một lượt mỗi vòng); test/chẩn đoán.
  int runCount = 0;

  /// Xong khi không còn lượt nào đang chạy (test chờ cái này).
  Future<void> get idle => _inFlight ?? Future<void>.value();

  /// Gọi sau khi có DB. Gọi nhiều lần vẫn chỉ khởi động một lần.
  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    // Bước bắt buộc trước lượt đầu: thu hồi `sending` treo từ lần chạy trước.
    await _reclaimStale();
    if (_disposed) return;
    _lastOnline = _network.isOnline;
    _subs
      ..add(_network.online.listen(_onNetwork))
      ..add(_saveRequests.listen((_) => _request()));
    if (_lastOnline) _request();
  }

  /// App quay lại foreground.
  void onResume() {
    final started = _started;
    if (started == null || _disposed) return;
    unawaited(
      _guard<void>(() async {
        await started;
        await _reclaimStale();
        _request();
      }),
    );
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
  }

  void _onNetwork(bool online) {
    final rising = online && !_lastOnline;
    _lastOnline = online;
    if (rising) _request();
  }

  void _request() {
    if (_disposed || !_network.isOnline) return;
    if (_inFlight != null) {
      _again = true;
      return;
    }
    _inFlight = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        runCount++;
        final replayAuxiliary = _replayAuxiliary;
        if (replayAuxiliary != null) await _guard<void>(replayAuxiliary);
        // Mỗi worker tự có mutex; lỗi một worker không chặn worker kia.
        for (final worker in _workers) {
          await _guard(worker.run);
        }
      } while (_again && !_disposed && _network.isOnline);
    } finally {
      _inFlight = null;
    }
  }

  Future<void> _reclaimStale() async {
    final now = _clock.nowUtc().toUtc();
    for (final store in _stores) {
      await _guard(
        () => store.reclaimStaleSending(
          updatedBeforeUtc: now.subtract(OutboxWorker.staleSendingAfter),
          nowUtc: now,
        ),
      );
    }
  }

  Future<void> _guard<T>(Future<T> Function() action) async {
    try {
      await action();
    } catch (error, stackTrace) {
      _onError?.call(error, stackTrace);
    }
  }
}
