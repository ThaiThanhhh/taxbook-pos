import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:dt13_pos/app.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/welcome/welcome_page.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/onboarding/data/household_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/sales/data/product_catalog_provider.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show ValueKey;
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
    industry: Industry.goodsDistribution,
  );
}

List<Override> _salesOverrides() {
  final now = reportClockNow();
  final today = DateTime(now.year, now.month, now.day);
  return [
    ledgerPageProvider(
      from: today,
      to: today,
      book: 'REVENUE',
    ).overrideWith((ref) async => const LedgerPage(items: [])),
    dailyProfitProvider(today).overrideWith(
      (ref) async => const DailyProfit(
        date: '2026-12-28',
        revenueVnd: 0,
        expenseVnd: 0,
        profitVnd: 0,
      ),
    ),
    productCatalogProvider.overrideWithValue(const _InstantCatalog()),
    onboardingPrefsProvider.overrideWithValue(const _DonePrefs()),
    loginOnlineProvider.overrideWithValue(true),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Chưa đăng nhập dùng DB trong bộ nhớ, đăng nhập xong mở DB theo tài khoản.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final platformRoute in [AppRoutes.login, AppRoutes.sales]) {
    testWidgets('f04_app_router_ignores_platform_route_$platformRoute', (
      tester,
    ) async {
      tester.platformDispatcher.defaultRouteNameTestValue = platformRoute;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      final storage = _PendingSessionStore();
      final pins = MemoryLocalPinStore();
      const pin = '135790';
      await pins.saveHash(user().phone, PinHasher.hash(pin));
      final container = ProviderContainer(
        overrides: [
          ..._salesOverrides(),
          appEnvProvider.overrideWithValue(_testEnv),
          sessionStoreProvider.overrideWithValue(storage),
          localPinStoreProvider.overrideWithValue(pins),
          householdRepositoryProvider.overrideWithValue(null),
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

      storage.read_.complete(
        session().copyWith(
          householdId: 'smoke-household',
          role: 'OWNER',
          householdConfirmed: true,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(router.state.uri.path, AppRoutes.pinGate);
      for (final digit in pin.split('')) {
        await tester.tap(find.byKey(ValueKey('numpad-$digit')));
        await tester.pump();
      }
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(router.state.uri.path, AppRoutes.home);
      expect(find.byType(PhonePage), findsNothing);
    });
  }

  testWidgets('App đọc token tại /splash rồi mở /welcome khi chưa đăng nhập', (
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

    expect(find.byType(WelcomePage), findsOneWidget);
    expect(container.read(appRouterProvider).state.uri.path, AppRoutes.welcome);

    // Guard chặn route bảo mật khi chưa đăng nhập.
    container.read(appRouterProvider).go(AppRoutes.sales);
    await tester.pumpAndSettle();

    expect(container.read(appRouterProvider).state.uri.path, AppRoutes.welcome);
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

    // Duyệt cả route lồng: 4 tab nằm trong StatefulShellRoute → branch.
    final paths = <String>{};
    void collect(Iterable<RouteBase> routes) {
      for (final r in routes) {
        if (r is GoRoute) paths.add(r.path);
        collect(r.routes);
      }
    }

    collect(container.read(appRouterProvider).configuration.routes);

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
