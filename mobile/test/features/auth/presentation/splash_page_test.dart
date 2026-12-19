import 'dart:async';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:dt13_pos/features/auth/presentation/splash/splash_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';

const AppEnv _testEnv = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost:3000/api/v1',
  enableFakeAuth: true,
  enableHttpLog: false,
);

/// Repo giữ bước `refresh` lại cho tới khi test gọi `gate.complete()`.
final class _GatedRepo extends FakeAuthRepository {
  _GatedRepo(super.now, this.gate);

  final Completer<void> gate;

  @override
  Future<AuthSession> refresh(AuthSession current) async {
    await gate.future;
    return super.refresh(current);
  }
}

/// Kho phiên mà mọi lần đọc đều ném lỗi (kho khóa hỏng).
class _BrokenStore extends MemorySessionStore {
  @override
  Future<AuthSession?> read() async => throw StateError('keystore hỏng');
}

/// Lần đọc đầu ném lỗi, lần sau trả `null` (chưa đăng nhập).
class _FlakyStore extends MemorySessionStore {
  int reads = 0;

  @override
  Future<AuthSession?> read() async {
    reads++;
    if (reads == 1) throw StateError('keystore hỏng');
    return null;
  }
}

List<Override> _overrides(
  MemorySessionStore store,
  FakeAuthRepository repo, {
  Duration minDuration = Duration.zero,
}) => [
  appEnvProvider.overrideWithValue(_testEnv),
  clockProvider.overrideWithValue(FakeClock(t0)),
  splashMinDurationProvider.overrideWithValue(minDuration),
  sessionStoreProvider.overrideWithValue(store),
  authRepositoryProvider.overrideWithValue(repo),
  localPinStoreProvider.overrideWithValue(MemoryLocalPinStore()),
  pinGateStoreProvider.overrideWithValue(MemoryPinGateStore()),
];

Future<GoRouter> _pump(
  WidgetTester tester,
  MemorySessionStore store,
  FakeAuthRepository repo,
) async {
  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashPage()),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(store, repo),
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  // Không dùng pumpAndSettle: thanh loading chạy mãi nên không bao giờ "yên".
  await tester.pump();
  return router;
}

void main() {
  testWidgets('render đúng spec M-00 khi đang mở phiên (loading)', (
    tester,
  ) async {
    final gate = Completer<void>();
    await _pump(
      tester,
      MemorySessionStore(
        session(expiresAt: t0.subtract(const Duration(hours: 1))),
      ),
      _GatedRepo(() => t0, gate),
    );

    expect(find.byKey(SplashPage.loadingKey), findsOneWidget);
    expect(find.byKey(SplashPage.retryKey), findsNothing);
    expect(find.text(SplashPage.appName), findsOneWidget);
    expect(find.text(SplashPage.tagline), findsOneWidget);
    expect(find.textContaining('Phiên bản'), findsOneWidget);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, const Color(0xFF145C4B));

    final bar = tester.getSize(find.byKey(SplashPage.loadingKey));
    expect(bar.width, 160);
    expect(bar.height, 4);

    gate.complete();
    await tester.pump();
  });

  test('AuthController giữ trạng thái loading tối thiểu 600ms', () async {
    final container = ProviderContainer(
      overrides: _overrides(
        MemorySessionStore(),
        FakeAuthRepository(() => t0),
        minDuration: const Duration(milliseconds: 600),
      ),
    );
    addTearDown(container.dispose);

    final watch = Stopwatch()..start();
    expect(
      container.read(authControllerProvider),
      isA<AsyncLoading<Object?>>(),
    );

    final state = await container.read(authControllerProvider.future);

    expect(state, const AuthState.signedOut());
    // Chừa 50ms sai số của bộ hẹn giờ.
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(550));
  });

  testWidgets('không crash khi provider lỗi, hiện nút Thử lại', (tester) async {
    final router = await _pump(
      tester,
      _BrokenStore(),
      FakeAuthRepository(() => t0),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(SplashPage.retryKey), findsOneWidget);
    expect(find.byKey(SplashPage.loadingKey), findsNothing);
    expect(find.text(SplashPage.errorText), findsOneWidget);
    expect(router.state.uri.path, AppRoutes.splash);
  });

  testWidgets('nút Thử lại ≥ 48dp, cao 52', (tester) async {
    await _pump(tester, _BrokenStore(), FakeAuthRepository(() => t0));
    await tester.pump();

    final size = tester.getSize(find.byKey(SplashPage.retryKey));
    expect(size.height, 52);
    expect(size.width, greaterThanOrEqualTo(48));
  });

  testWidgets('bấm Thử lại → mở phiên lại và hết lỗi', (tester) async {
    final store = _FlakyStore();
    await _pump(tester, store, FakeAuthRepository(() => t0));
    await tester.pump();
    expect(find.byKey(SplashPage.retryKey), findsOneWidget);

    await tester.tap(find.byKey(SplashPage.retryKey));
    await tester.pump();
    await tester.pump();

    expect(store.reads, 2);
    expect(find.byKey(SplashPage.retryKey), findsNothing);
    expect(find.byKey(SplashPage.loadingKey), findsOneWidget);
  });
}
