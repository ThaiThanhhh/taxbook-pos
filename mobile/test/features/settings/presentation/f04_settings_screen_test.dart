import 'dart:async';

import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:dt13_pos/features/settings/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';

const _welcomeStubText = 'WELCOME_STUB';
const _secretError = 'SecureStorage keystore failure: token=abc123';

/// Kho phiên giả: ghi lại thứ tự sự kiện; [onClear] quyết định kết quả.
class _FakeTokenStorage extends MemorySessionStore {
  _FakeTokenStorage(this.events, {required this.onClear}) : super(session());

  final List<String> events;
  Future<void> Function(int call) onClear;
  int clearCalls = 0;

  @override
  Future<AuthSession?> read() async => current;

  @override
  Future<void> clear() async {
    clearCalls++;
    events.add('clear:start');
    await onClear(clearCalls);
    events.add('clear:done');
  }
}

/// BankSettingsStore không làm gì; ngăn FlutterSecureStorage chạy trong test.
final class _NoopBankStore implements BankSettingsStore {
  @override
  Future<BankSettings> load() async => const BankSettings();

  @override
  Future<void> save(BankSettings settings) async {}

  @override
  Future<void> markSynced() async {}
}

class _Harness {
  _Harness(this.router, this.storage);

  final GoRouter router;
  final _FakeTokenStorage storage;

  String get path => router.state.uri.path;
}

Future<_Harness> _pumpSettings(
  WidgetTester tester, {
  required Future<void> Function(int call) onClear,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final events = <String>[];
  final storage = _FakeTokenStorage(events, onClear: onClear);
  final router = GoRouter(
    initialLocation: AppRoutes.settings,
    routes: [
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.welcome,
        builder: (_, _) {
          events.add('route:welcome');
          return const Scaffold(body: Text(_welcomeStubText));
        },
      ),
    ],
  );
  addTearDown(router.dispose);

  final harness = _Harness(router, storage);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...authTestOverrides(store: storage),
        bankSettingsStoreProvider.overrideWithValue(_NoopBankStore()),
        shopProfileStoreProvider.overrideWithValue(MemoryShopProfileStore()),
        onboardingPrefsProvider.overrideWithValue(
          MemoryOnboardingPrefs(done: true),
        ),
        outboxSummaryProvider.overrideWith(
          (ref) => Stream.multi((controller) {
            controller.add(OutboxSummary.empty);
          }),
        ),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

/// Bấm tile Đăng xuất → bấm nút xác nhận trong dialog.
Future<void> _tapLogoutTile(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('settings-tile-logout')));
  await tester.pumpAndSettle(); // dialog hiện ra
  await tester.tap(find.byKey(const ValueKey('logout-confirm')));
  await tester.pump(); // dialog đóng, _logout() bắt đầu, spinner được set
}

void main() {
  testWidgets('Đăng xuất thành công: xoá token rồi về màn chào mừng', (
    tester,
  ) async {
    final h = await _pumpSettings(tester, onClear: (_) async {});

    expect(find.text('Tùy chỉnh'), findsOneWidget);
    await _tapLogoutTile(tester);
    await tester.pumpAndSettle();

    expect(h.storage.clearCalls, 1);
    expect(h.path, AppRoutes.welcome);
    expect(find.text(_welcomeStubText), findsOneWidget);
    expect(h.storage.events, ['clear:start', 'clear:done', 'route:welcome']);
  });

  testWidgets('Dialog xác nhận: bấm "Ở lại" thì không đăng xuất', (
    tester,
  ) async {
    final h = await _pumpSettings(tester, onClear: (_) async {});

    await tester.tap(find.byKey(const ValueKey('settings-tile-logout')));
    await tester.pumpAndSettle();

    // Dialog xuất hiện
    expect(find.text('Đăng xuất?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('logout-cancel')));
    await tester.pumpAndSettle();

    // Vẫn trên màn Cài đặt
    expect(h.storage.clearCalls, 0);
    expect(h.path, AppRoutes.settings);
    expect(find.text(_welcomeStubText), findsNothing);
  });

  testWidgets('Đang xoá token: spinner hiện, bấm lặp không gọi clear thêm', (
    tester,
  ) async {
    final completer = Completer<void>();
    final h = await _pumpSettings(tester, onClear: (_) => completer.future);

    await _tapLogoutTile(tester);
    await tester.pump();

    expect(h.storage.clearCalls, 1);
    expect(h.path, AppRoutes.settings);
    expect(find.text(_welcomeStubText), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Body đã được thay bằng spinner → tile logout không còn trong cây,
    // không thể bấm lặp; chỉ cần xác nhận clear chỉ chạy một lần.
    await tester.pump();
    expect(h.storage.clearCalls, 1);
    expect(h.storage.events, ['clear:start']);

    completer.complete();
    await tester.pumpAndSettle();

    expect(h.path, AppRoutes.welcome);
    expect(find.text(_welcomeStubText), findsOneWidget);
    expect(h.storage.clearCalls, 1);
  });

  testWidgets('Lỗi xoá token: hiện AlertDialog không lộ chi tiết kỹ thuật', (
    tester,
  ) async {
    final h = await _pumpSettings(
      tester,
      onClear: (_) async {
        throw Exception(_secretError);
      },
    );

    await _tapLogoutTile(tester);
    await tester.pumpAndSettle();

    // AlertDialog xuất hiện, nội dung không lộ stack trace hay token
    expect(find.text('Đăng xuất chưa thành công'), findsOneWidget);
    expect(find.textContaining('abc123'), findsNothing);
    expect(find.textContaining('keystore'), findsNothing);

    // Vẫn ở màn Cài đặt
    expect(h.path, AppRoutes.settings);
    expect(find.text(_welcomeStubText), findsNothing);

    // Đóng dialog → trở lại Cài đặt bình thường
    await tester.tap(find.text('Đóng'));
    await tester.pumpAndSettle();

    expect(find.text('Tùy chỉnh'), findsOneWidget);
    expect(h.path, AppRoutes.settings);
  });

  testWidgets('Rời Cài đặt khi clear đang chờ: không cập nhật widget đã huỷ', (
    tester,
  ) async {
    final completer = Completer<void>();
    final h = await _pumpSettings(tester, onClear: (_) => completer.future);

    await _tapLogoutTile(tester);
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());

    completer.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(h.storage.events, isNot(contains('route:welcome')));
  });

  test('logout_message_names_unsynced_profile_bank_and_orders', () {
    expect(
      logoutPendingMessage(const LogoutPendingSync()),
      contains('vẫn được giữ trên máy này'),
    );
    expect(
      logoutPendingMessage(
        const LogoutPendingSync(profile: true, bank: true, orders: 2),
      ),
      contains('hồ sơ quán, thông tin ngân hàng, 2 đơn hàng'),
    );
    expect(
      logoutPendingMessage(const LogoutPendingSync(orders: 1)),
      contains('Nên đồng bộ trước khi đăng xuất'),
    );
  });

  testWidgets('có mục chưa gửi: cảnh báo và Đồng bộ trước không đăng xuất', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final storage = _FakeTokenStorage([], onClear: (_) async {});
    final router = GoRouter(
      initialLocation: AppRoutes.settings,
      routes: [
        GoRoute(
          path: AppRoutes.settings,
          builder: (_, _) => const SettingsScreen(),
        ),
        GoRoute(
          path: AppRoutes.syncStatus,
          builder: (_, _) => const Scaffold(body: Text('SYNC_STUB')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...authTestOverrides(store: storage),
          bankSettingsStoreProvider.overrideWithValue(
            MemoryBankSettingsStore(
              const BankSettings(accountNumber: '1', pendingSync: true),
            ),
          ),
          shopProfileStoreProvider.overrideWithValue(
            MemoryShopProfileStore(
              const ShopProfile(shopName: 'Quán', pendingSync: true),
            ),
          ),
          outboxSummaryProvider.overrideWith(
            (ref) => Stream.multi((controller) {
              controller.add(
                const OutboxSummary(waiting: 2, needsReview: 1),
              );
            }),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('settings-tile-logout')));
    await tester.pumpAndSettle();

    expect(find.textContaining('hồ sơ quán'), findsOneWidget);
    expect(find.textContaining('3 đơn hàng'), findsOneWidget);
    expect(find.byKey(const ValueKey('logout-sync')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('logout-sync')));
    await tester.pumpAndSettle();

    expect(storage.clearCalls, 0);
    expect(find.text('SYNC_STUB'), findsOneWidget);
  });
}
