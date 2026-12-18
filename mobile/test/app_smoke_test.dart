import 'dart:async';

import 'package:dt13_pos/app.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/sales/data/product_catalog_provider.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/auth_fakes.dart';

const _testEnv = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost:3000/api/v1',
  enableHttpLog: false,
);

/// Kho phiên mà lần đọc phiên chờ test cho chạy (giữ app ở /splash).
final class _PendingSessionStore extends MemorySessionStore {
  final Completer<AuthSession?> read_ = Completer<AuthSession?>();
  int readCalls = 0;

  @override
  Future<AuthSession?> read() {
    readCalls++;
    return read_.future;
  }
}

/// /sales đọc danh mục món từ DB. Smoke test chỉ kiểm điều hướng nên thay
/// bằng catalog trả ngay, không mở SQLite hay asset trong fake-async.
final class _InstantCatalog implements ProductCatalog {
  const _InstantCatalog();

  @override
  Future<List<Product>> listForSale() async => const [];
}

/// Onboarding luôn "xong" trong smoke test — test kiểm auth/router, không
/// kiểm onboarding flow.
final class _DonePrefs implements OnboardingPrefs {
  const _DonePrefs();
  @override
  Future<bool> isDone() async => true;
  @override
  Future<void> markDone() async {}
  @override
  Future<void> saveSetup(BusinessSetup setup) async {}
  @override
  Future<BusinessSetup?> readSetup() async => const BusinessSetup(
    shopName: 'Quán Test',
    phone: '',
    industry: Industry.fb,
  );
}

List<Override> _salesOverrides() => [
  productCatalogProvider.overrideWithValue(const _InstantCatalog()),
  onboardingPrefsProvider.overrideWithValue(const _DonePrefs()),
  loginOnlineProvider.overrideWithValue(true),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final platformRoute in [AppRoutes.login, AppRoutes.sales]) {
    testWidgets('f04_app_router_ignores_platform_route_$platformRoute', (
      tester,
    ) async {
      tester.platformDispatcher.defaultRouteNameTestValue = platformRoute;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      final storage = _PendingSessionStore();
      final container = ProviderContainer(
        overrides: [
          ..._salesOverrides(),
          appEnvProvider.overrideWithValue(_testEnv),
          sessionStoreProvider.overrideWithValue(storage),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          clockProvider.overrideWithValue(FakeClock(t0)),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const Dt13App()),
      );
      await tester.pump();

      final router = container.read(appRouterProvider);
      expect(router.state.uri.path, AppRoutes.splash);
      expect(find.byType(PhonePage), findsNothing);
      expect(storage.readCalls, 1);

      storage.read_.complete(session());
      await tester.pumpAndSettle();
      expect(router.state.uri.path, AppRoutes.sales);
      expect(find.byType(PhonePage), findsNothing);
    });
  }

  testWidgets('App đọc token tại /splash rồi mở /login khi chưa đăng nhập', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        ..._salesOverrides(),
        appEnvProvider.overrideWithValue(_testEnv),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const Dt13App()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nhập số điện thoại'), findsOneWidget);
    expect(container.read(appRouterProvider).state.uri.path, AppRoutes.login);

    // Guard chặn route bảo mật khi chưa đăng nhập.
    container.read(appRouterProvider).go(AppRoutes.sales);
    await tester.pumpAndSettle();

    expect(container.read(appRouterProvider).state.uri.path, AppRoutes.login);
    expect(find.text('Bán hàng'), findsNothing);
  });

  test('Mọi route khai báo trong AppRoutes đều có trong GoRouter', () {
    final container = ProviderContainer(
      overrides: [
        ..._salesOverrides(),
        appEnvProvider.overrideWithValue(_testEnv),
      ],
    );
    addTearDown(container.dispose);

    final paths = container
        .read(appRouterProvider)
        .configuration
        .routes
        .whereType<GoRoute>()
        .map((r) => r.path)
        .toSet();

    expect(paths, containsAll(AppRoutes.all));
    expect(kDebugMode, isTrue);
    expect(paths, contains(AppRoutes.designGallery));
  });

  test('ApiClient dùng baseUrl theo môi trường', () {
    final container = ProviderContainer(
      overrides: [
        ..._salesOverrides(),
        appEnvProvider.overrideWithValue(_testEnv),
      ],
    );
    addTearDown(container.dispose);

    final client = container.read(apiClientProvider);
    expect(client.dio.options.baseUrl, _testEnv.apiBaseUrl);
  });
}
