import 'dart:async';

import 'package:dt13_pos/features/sync/data/sync_providers.dart';
import 'package:dt13_pos/features/sync/domain/sync_coordinator.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bọc toàn app: khởi động [SyncCoordinator] và báo khi app quay lại
/// foreground. Không vẽ gì, không chặn UI, không dialog.
///
/// Mỗi tài khoản có DB (và outbox) riêng nên đổi tài khoản thì
/// [syncCoordinatorProvider] dựng coordinator mới; host luôn theo bản hiện tại
/// và khởi động nó, không giữ bản cũ đã bị dispose.
class SyncLifecycleHost extends ConsumerStatefulWidget {
  const SyncLifecycleHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SyncLifecycleHost> createState() => _SyncLifecycleHostState();
}

class _SyncLifecycleHostState extends ConsumerState<SyncLifecycleHost> {
  late SyncCoordinator _coordinator;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _coordinator = ref.read(syncCoordinatorProvider);
    unawaited(_coordinator.start());
    _lifecycle = AppLifecycleListener(onResume: () => _coordinator.onResume());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Coordinator đổi (đổi tài khoản) → khởi động bản mới.
    ref.listen<SyncCoordinator>(syncCoordinatorProvider, (_, next) {
      _coordinator = next;
      unawaited(next.start());
    });
    return widget.child;
  }
}
