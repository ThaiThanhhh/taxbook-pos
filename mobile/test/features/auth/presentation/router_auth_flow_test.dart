import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/splash/splash_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';

const AppEnv _testEnv = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost:3000/api/v1',
  enableFakeAuth: true,
  enableHttpLog: false,
);

class _Stub extends StatelessWidget {
  const _Stub(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(text)));
}

/// Cùng cách nối với `appRouterProvider` thật (guard + AuthRefreshListenable
/// + SplashPage thật) nhưng màn đích là bản giả, không kéo SQLite.
final _testRouterProvider = Provider<GoRouter>((ref) {
  final refresh = AuthRefreshListenable(ref);
  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    redirect: (_, state) =>
        authRedirect(ref.read(authControllerProvider), state.uri.path),
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (_, _) => const _Stub('WELCOME'),
      ),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const _Stub('LOGIN')),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const _Stub('ONBOARDING'),
      ),
      GoRoute(path: AppRoutes.home, builder: (_, _) => const _Stub('HOME')),
      GoRoute(path: AppRoutes.sales, builder: (_, _) => const _Stub('POS')),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const _Stub('SETTINGS'),
      ),
      // Thêm pinGate stub để guard không loop khi có session + chưa có PIN.
      GoRoute(
        path: AppRoutes.pinGate,
        builder: (_, _) => const _Stub('PIN_GATE'),
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

/// Mô phỏng mất mạng: refresh luôn ném [Offline].
final class _OfflineRepo extends FakeAuthRepository {
  _OfflineRepo(super.now);

  @override
  Future<AuthSession> refresh(AuthSession current) async =>
      throw const Offline();
}

Future<(ProviderContainer, GoRouter)> _pump(
  WidgetTester tester,
  MemorySessionStore store, {
  FakeAuthRepository? repo,
  MemoryLocalPinStore? localPins,
}) async {
  final container = ProviderContainer(
    overrides: [
      appEnvProvider.overrideWithValue(_testEnv),
      clockProvider.overrideWithValue(FakeClock(t0)),
      splashMinDurationProvider.overrideWithValue(Duration.zero),
      sessionStoreProvider.overrideWithValue(store),
      authRepositoryProvider.overrideWithValue(
        repo ?? FakeAuthRepository(() => t0),
      ),
      localPinStoreProvider.overrideWithValue(
        localPins ?? MemoryLocalPinStore(),
      ),
      pinGateStoreProvider.overrideWithValue(MemoryPinGateStore()),
    ],
  );
  addTearDown(container.dispose);
  final router = container.read(_testRouterProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (container, router);
}

AuthSession _valid({bool setupDone = true}) =>
    session(setupDone: setupDone, expiresAt: t0.add(const Duration(hours: 1)));

AuthSession _expired({String refresh = 'fake-refresh-1'}) => session(
  refresh: refresh,
  expiresAt: t0.subtract(const Duration(minutes: 5)),
);

void main() {
  testWidgets('chưa login → /welcome', (tester) async {
    final (_, router) = await _pump(tester, MemorySessionStore());

    expect(router.state.uri.path, AppRoutes.welcome);
    expect(find.text('WELCOME'), findsOneWidget);
  });

  testWidgets('login + chưa setup hộ → /onboarding', (tester) async {
    final (_, router) = await _pump(
      tester,
      MemorySessionStore(_valid(setupDone: false)),
    );

    expect(router.state.uri.path, AppRoutes.onboarding);
    expect(find.text('ONBOARDING'), findsOneWidget);
  });

  testWidgets('login + đã setup hộ → /home', (tester) async {
    final (_, router) = await _pump(tester, MemorySessionStore(_valid()));

    expect(router.state.uri.path, AppRoutes.home);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('token hết hạn → refresh OK → /home và lưu token mới', (
    tester,
  ) async {
    final store = MemorySessionStore(_expired());
    final (_, router) = await _pump(tester, store);

    expect(router.state.uri.path, AppRoutes.home);
    expect(store.saves, 1);
    expect(store.current?.accessToken, startsWith('fake-access-'));
  });

  testWidgets('refresh bị từ chối → xóa phiên → /welcome', (tester) async {
    final store = MemorySessionStore(_expired(refresh: 'bi-thu-hoi'));
    final (_, router) = await _pump(tester, store);

    expect(router.state.uri.path, AppRoutes.welcome);
    expect(store.current, isNull);
  });

  testWidgets('mất mạng + đã từng đăng nhập → vào /home, offlineGrace', (
    tester,
  ) async {
    final store = MemorySessionStore(_expired());
    final (container, router) = await _pump(
      tester,
      store,
      repo: _OfflineRepo(() => t0),
    );

    expect(router.state.uri.path, AppRoutes.home);
    expect(container.read(authControllerProvider).value?.offlineGrace, isTrue);
    expect(store.current, isNotNull, reason: 'không xóa phiên khi mất mạng');
  });

  testWidgets('đăng xuất → guard tự đưa về /welcome', (tester) async {
    final store = MemorySessionStore(_valid());
    final (container, router) = await _pump(tester, store);
    expect(router.state.uri.path, AppRoutes.home);

    await container.read(authControllerProvider.notifier).logout();
    await tester.pumpAndSettle();

    expect(router.state.uri.path, AppRoutes.welcome);
    expect(store.current, isNull);
  });

  testWidgets('chưa login mà vào thẳng /settings → bị chặn về /welcome', (
    tester,
  ) async {
    final (_, router) = await _pump(tester, MemorySessionStore());

    router.go(AppRoutes.settings);
    await tester.pumpAndSettle();

    expect(router.state.uri.path, AppRoutes.welcome);
  });

  testWidgets('hoàn tất thiết lập hộ → router cho vào /home', (tester) async {
    final store = MemorySessionStore(_valid(setupDone: false));
    final (container, router) = await _pump(tester, store);
    expect(router.state.uri.path, AppRoutes.onboarding);

    await container
        .read(authControllerProvider.notifier)
        .completeHouseholdSetup();
    router.go(AppRoutes.home);
    await tester.pumpAndSettle();

    expect(router.state.uri.path, AppRoutes.home);
    expect(store.current?.user.householdSetupDone, isTrue);
  });
}
