import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dt13_pos/core/network/connectivity_network_status.dart';
import 'package:dt13_pos/core/ports/network_status.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'network_status_provider.g.dart';

/// Một [NetworkStatus] cho cả app. Test override bằng bản giả.
@Riverpod(keepAlive: true)
NetworkStatus networkStatus(Ref ref) {
  final status = ConnectivityNetworkStatus(Connectivity());
  ref.onDispose(() => unawaited(status.dispose()));
  return status;
}

/// Trạng thái mạng cho UI: phát giá trị hiện tại trước, rồi từng lần đổi.
///
/// Test widget override thẳng provider này bằng `Stream.value(...)`.
@Riverpod(keepAlive: true)
Stream<bool> networkOnline(Ref ref) async* {
  final status = ref.watch(networkStatusProvider);
  yield status.isOnline;
  yield* status.online;
}
