import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool allowed(
    String url, {
    bool pause = true,
    bool isWeb = false,
    String phase2AllowedHost = '',
    TargetPlatform platform = TargetPlatform.android,
  }) => isSandboxCatalogWriteTarget(
    AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: url,
      enableHttpLog: false,
      pauseOfflineReplay: pause,
      phase2AllowedHost: phase2AllowedHost,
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
    const host = 'phase2-qa.trycloudflare.com';
    const url = 'https://$host/api/v1';

    test('accepts only the configured Cloudflare host', () {
      expect(allowed(url, phase2AllowedHost: host), isTrue);
      expect(allowed(url, phase2AllowedHost: host, isWeb: true), isTrue);
      expect(
        allowed(url, phase2AllowedHost: host, platform: TargetPlatform.windows),
        isTrue,
      );
    });

    test('rejects a different host even on the same suffix', () {
      expect(
        allowed(url, phase2AllowedHost: 'other.trycloudflare.com'),
        isFalse,
      );
      expect(allowed(url), isFalse);
    });

    test('rejects when PAUSE_OFFLINE_REPLAY is false', () {
      expect(allowed(url, phase2AllowedHost: host, pause: false), isFalse);
    });

    test('rejects bare trycloudflare.com and non-Cloudflare hosts', () {
      expect(
        allowed(
          'https://trycloudflare.com/api/v1',
          phase2AllowedHost: 'trycloudflare.com',
        ),
        isFalse,
      );
      expect(
        allowed(
          'https://phase2.trytexture.io/api/v1',
          phase2AllowedHost: 'phase2.trytexture.io',
        ),
        isFalse,
      );
      expect(
        allowed(
          'https://evil.example.com/api/v1',
          phase2AllowedHost: 'evil.example.com',
        ),
        isFalse,
      );
    });

    test('rejects http on the configured tunnel host', () {
      expect(
        allowed('http://$host/api/v1', phase2AllowedHost: host),
        isFalse,
      );
    });
  });
}
