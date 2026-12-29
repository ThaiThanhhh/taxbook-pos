import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool allowed(
    String url, {
    bool pause = true,
    bool isWeb = false,
    TargetPlatform platform = TargetPlatform.android,
  }) => isSandboxCatalogWriteTarget(
    AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: url,
      enableHttpLog: false,
      pauseOfflineReplay: pause,
    ),
    platform: platform,
    isWeb: isWeb,
  );

  test('permits Android host alias with legacy replay paused', () {
    const url = 'http://10.0.2.2:3000/api/v1';
    expect(allowed(url), isTrue);
    expect(allowed(url, pause: false), isFalse);
    expect(allowed(url, isWeb: true), isFalse);
    expect(allowed(url, platform: TargetPlatform.windows), isFalse);
  });

  test('retains local targets without accepting arbitrary remote hosts', () {
    expect(allowed('http://localhost:3000/api/v1'), isTrue);
    expect(allowed('http://127.0.0.1:3000/api/v1'), isTrue);
    expect(allowed('http://10.0.2.3:3000/api/v1'), isFalse);
    expect(allowed('https://10.0.2.2:3000/api/v1'), isFalse);
  });
}
