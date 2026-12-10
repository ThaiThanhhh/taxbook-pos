import 'dart:async';

import 'package:dt13_pos/features/sync/data/sync_providers.dart';
import 'package:dt13_pos/features/sync/domain/sync_coordinator.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bọc toàn app: khởi động [SyncCoordinator] một lần và báo khi app quay lại
/// foreground. Không vẽ gì, không chặn UI, không dialog.
class SyncLifecycleHost extends ConsumerStatefulWidget {
  const SyncLifecycleHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SyncLifecycleHost> createState() => _SyncLifecycleHostState();
}

class _SyncLifecycleHostState extends ConsumerState<SyncLifecycleHost> {
  late final SyncCoordinator _coordinator;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _coordinator = ref.read(syncCoordinatorProvider);
    unawaited(_coordinator.start());
    _lifecycle = AppLifecycleListener(onResume: _coordinator.onResume);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
