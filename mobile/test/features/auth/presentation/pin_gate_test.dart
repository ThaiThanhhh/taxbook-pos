import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/pin_gate/pin_gate_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/splash/splash_page.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';

const _testEnv = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost:3000/api/v1',
  enableFakeAuth: true,
  enableHttpLog: false,
);

const _phone = '0901234567';
const _goodPin = '246813';

class _Stub extends StatelessWidget {
  const _Stub(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(text)));
}

GoRouter _buildRouter(ProviderContainer container) {
  final refresh = _AuthNotifier(container);
  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    redirect: (_, state) =>
        authRedirect(container.read(authControllerProvider), state.uri.path),
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const _Stub('LOGIN')),
      GoRoute(path: AppRoutes.home, builder: (_, _) => const _Stub('HOME')),
      GoRoute(path: AppRoutes.sales, builder: (_, _) => const _Stub('POS')),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const _Stub('ONBOARDING'),
      ),
      GoRoute(
        path: AppRoutes.pinGate,
        builder: (_, _) => const PinGatePage(phone: _phone),
      ),
    ],
  );
  return router;
}

/// Lắng nghe authController qua container (không cần Ref).
class _AuthNotifier extends ChangeNotifier {
  _AuthNotifier(ProviderContainer c) {
    _sub = c.listen(authControllerProvider, (_, _) => notifyListeners());
  }

  late final ProviderSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}

/// Dựng app với phiên có PIN đã lưu (hoặc chưa lưu).
/// Chờ [authControllerProvider] load xong TRƯỚC khi dựng router để tránh race.
Future<(ProviderContainer, GoRouter)> _pump(
  WidgetTester tester, {
  required MemoryLocalPinStore localPins,
  MemoryPinGateStore? gates,
  bool online = true,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      appEnvProvider.overrideWithValue(_testEnv),
      clockProvider.overrideWithValue(FakeClock(t0)),
      splashMinDurationProvider.overrideWithValue(Duration.zero),
      sessionStoreProvider.overrideWithValue(
        MemorySessionStore(
          session(
            setupDone: true,
            access: 'fake-access-1',
            refresh: '${FakeAuthRepository.refreshPrefix}1',
          ),
        ),
      ),
      authRepositoryProvider.overrideWithValue(
        FakeAuthRepository(() => t0)..seedRegistered(_phone),
      ),
      localPinStoreProvider.overrideWithValue(localPins),
      pinGateStoreProvider.overrideWithValue(gates ?? MemoryPinGateStore()),
      loginOnlineProvider.overrideWithValue(online),
      hapticProvider.overrideWithValue(() {}),
      errorHapticProvider.overrideWithValue(() {}),
    ],
  );
  addTearDown(container.dispose);

  // Đợi build() hoàn thành (đọc SecureStorage qua localPinStore mock).
  await container.read(authControllerProvider.future);

  final router = _buildRouter(container);
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  // Vài pump để router xử lý redirect đồng bộ.
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return (container, router);
}

Future<void> _tapPin(WidgetTester t, String pin) async {
  for (final d in pin.split('')) {
    await t.tap(find.byKey(ValueKey('numpad-$d')));
    await t.pump();
  }
}

/// Drain async sau thao tác: controller delay 200ms + flash 600ms + redirect.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Pump không-settling để tránh ticker con trỏ nháy.
Future<void> _drain(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('PinHasher', () {
    test('băm deterministic, 64 hex, khác PIN khác hash', () {
      final a = PinHasher.hash(_goodPin);
      expect(a, PinHasher.hash(_goodPin));
      expect(a.length, 64);
      expect(a, isNot(PinHasher.hash('135790')));
    });

    test('matches đúng PIN, sai PIN không khớp', () {
      final stored = PinHasher.hash(_goodPin);
      expect(PinHasher.matches(_goodPin, stored), isTrue);
      expect(PinHasher.matches('135790', stored), isFalse);
    });
  });

  group('M-05 · PIN gate hằng ngày', () {
    testWidgets('có PIN đã lưu → router vào /pin/gate, nhập đúng → /pos', (
      tester,
    ) async {
      final localPins = MemoryLocalPinStore({_phone: PinHasher.hash(_goodPin)});
      final (_, router) = await _pump(tester, localPins: localPins);

      expect(router.state.uri.path, AppRoutes.pinGate);
      expect(find.textContaining('Chào chủ quán'), findsOneWidget);
      expect(find.textContaining('Nhập mã PIN để vào'), findsOneWidget);
      expect(find.text('POS'), findsNothing);

      await _tapPin(tester, _goodPin);
      await _settle(tester);

      expect(router.state.uri.path, AppRoutes.home);
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('sai PIN → đếm lần thử còn lại, ở lại gate', (tester) async {
      final localPins = MemoryLocalPinStore({_phone: PinHasher.hash(_goodPin)});
      final (_, router) = await _pump(tester, localPins: localPins);
      expect(router.state.uri.path, AppRoutes.pinGate);

      await _tapPin(tester, '135790');
      await _settle(tester);

      expect(router.state.uri.path, AppRoutes.pinGate);
      expect(find.textContaining('Còn 4 lần thử'), findsOneWidget);
    });

    testWidgets('sai 5 lần → khóa, link Quên mã PIN hiện ra', (tester) async {
      final localPins = MemoryLocalPinStore({_phone: PinHasher.hash(_goodPin)});
      final gates = MemoryPinGateStore();
      final (_, router) = await _pump(
        tester,
        localPins: localPins,
        gates: gates,
      );
      expect(router.state.uri.path, AppRoutes.pinGate);

      for (var i = 0; i < 5; i++) {
        await _tapPin(tester, '135790');
        await _settle(tester);
      }

      expect(router.state.uri.path, AppRoutes.pinGate);
      final gate = await gates.read(_phone);
      expect(gate.lockedUntil, isNotNull);
      expect(find.textContaining('Quên mã PIN?'), findsOneWidget);
      expect(find.text('POS'), findsNothing);
    });

    testWidgets('chưa có PIN → vào thẳng /pos (máy này chưa đặt PIN)', (
      tester,
    ) async {
      // Không có hash lưu → _hasLocalPin = false → localPinVerified = true
      // → không qua gate.
      final (_, router) = await _pump(tester, localPins: MemoryLocalPinStore());
      expect(router.state.uri.path, AppRoutes.home);
    });

    testWidgets(
      'PinGatePage chế độ create: đặt PIN 2 lần → lưu hash + markVerified',
      (tester) async {
        // Dựng PinGatePage trực tiếp trong chế độ create (không qua router
        // để tránh phụ thuộc vào kết quả restore).
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final localPins = MemoryLocalPinStore();
        final container = ProviderContainer(
          overrides: [
            appEnvProvider.overrideWithValue(_testEnv),
            // authTestOverrides đã bao gồm clock + splashMin + sessionStore + repo + localPin + gateStore.
            ...authTestOverrides(
              store: MemorySessionStore(
                session(
                  setupDone: true,
                  access: 'fake-access-1',
                  refresh: '${FakeAuthRepository.refreshPrefix}1',
                ),
              ),
              localPins: localPins,
            ),
            hapticProvider.overrideWithValue(() {}),
            errorHapticProvider.overrideWithValue(() {}),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authControllerProvider.future);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: PinGatePage(phone: _phone)),
          ),
        );
        await _drain(tester);

        expect(find.textContaining('Đặt mã PIN thiết bị'), findsOneWidget);

        await _tapPin(tester, _goodPin);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(
          find.byKey(const ValueKey('pin-create-confirm-boxes')),
        );
        await tester.pump();
        await _tapPin(tester, _goodPin);
        await _settle(tester);

        // Sau khi create thành công: hash được lưu.
        final stored = await localPins.readHash(_phone);
        expect(stored, isNotNull);
        expect(PinHasher.matches(_goodPin, stored!), isTrue);
      },
    );

    testWidgets('PIN yếu bị chặn trong chế độ create', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final localPins = MemoryLocalPinStore();
      final container = ProviderContainer(
        overrides: [
          appEnvProvider.overrideWithValue(_testEnv),
          ...authTestOverrides(
            store: MemorySessionStore(
              session(
                setupDone: true,
                access: 'fake-access-1',
                refresh: '${FakeAuthRepository.refreshPrefix}1',
              ),
            ),
            localPins: localPins,
          ),
          hapticProvider.overrideWithValue(() {}),
          errorHapticProvider.overrideWithValue(() {}),
        ],
      );
      addTearDown(container.dispose);
      await container.read(authControllerProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: PinGatePage(phone: _phone)),
        ),
      );
      await _drain(tester);

      await _tapPin(tester, '123456');
      await tester.pump();
      expect(find.textContaining('PIN quá dễ đoán'), findsOneWidget);
      final stored = await localPins.readHash(_phone);
      expect(stored, isNull);
    });

    testWidgets('offline + PIN đã lưu → banner hiện, nhập đúng vào /pos', (
      tester,
    ) async {
      final localPins = MemoryLocalPinStore({_phone: PinHasher.hash(_goodPin)});
      final (_, router) = await _pump(
        tester,
        localPins: localPins,
        online: false,
      );

      expect(router.state.uri.path, AppRoutes.pinGate);
      expect(find.byType(OfflineBanner), findsOneWidget);

      await _tapPin(tester, _goodPin);
      await _settle(tester);
      expect(router.state.uri.path, AppRoutes.home);
    });
  });
}
