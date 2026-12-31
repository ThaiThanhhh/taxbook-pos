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

  group('HTTPS Cloudflare tunnel (Phase2 QA)', () {
    test('accepts trycloudflare.com subdomain when replay paused', () {
      const url =
          'https://phase2-qa.trycloudflare.com/api/v1';
      expect(allowed(url), isTrue);
      expect(allowed(url, isWeb: true), isTrue);
      expect(allowed(url, platform: TargetPlatform.windows), isTrue);
    });

    test('rejects when PAUSE_OFFLINE_REPLAY is false', () {
      expect(
        allowed(
          'https://phase2-qa.trycloudflare.com/api/v1',
          pause: false,
        ),
        isFalse,
      );
    });

    test('rejects bare trycloudflare.com without subdomain', () {
      expect(allowed('https://trycloudflare.com/api/v1'), isFalse);
    });

    test('rejects arbitrary https host', () {
      expect(allowed('https://evil.example.com/api/v1'), isFalse);
      expect(allowed('https://taxbook.vn/api/v1'), isFalse);
    });

    test('rejects http on cloudflare tunnel host', () {
      expect(
        allowed(
          'http://phase2-qa.trycloudflare.com/api/v1',
        ),
        isFalse,
      );
    });
  });
}
