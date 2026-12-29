@Tags(['golden'])
library;

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/presentation/forgot_pin/forgot_pin_page.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/phone_change/phone_change_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';
import '../../../support/login_harness.dart';

/// Cập nhật: flutter test --update-goldens test/features/auth/presentation/m10ef_golden_test.dart

const _size = Size(390, 844);
const _dpr = 1.0;
const _phone = '0901234567';
const _newPhone = '0912345678';

Widget _stub(String l) => Scaffold(body: Center(child: Text(l)));

// ── M-10e setup ──────────────────────────────────────────────────────────────

Future<GoRouter> _pumpForgotPin(WidgetTester t) async {
  t.view.physicalSize = _size;
  t.view.devicePixelRatio = _dpr;
  addTearDown(t.view.reset);

  final clock = FakeClock(t0);
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(clock),
      splashMinDurationProvider.overrideWithValue(Duration.zero),
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(
        FakeAuthRepository(() => clock.now)..seedRegistered(_phone),
      ),
      localPinStoreProvider.overrideWithValue(MemoryLocalPinStore()),
      pinGateStoreProvider.overrideWithValue(MemoryPinGateStore()),
      loginOnlineProvider.overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);

  final router = GoRouter(
    initialLocation: AppRoutes.login,
    routes: [
      GoRoute(path: AppRoutes.login, builder: (_, _) => _stub('LOGIN')),
      GoRoute(
        path: AppRoutes.pinForgot,
        builder: (_, s) => ForgotPinPage(phone: s.extra! as String),
      ),
      GoRoute(path: AppRoutes.support, builder: (_, _) => _stub('SUPPORT')),
    ],
  );
  addTearDown(router.dispose);

  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
      ),
    ),
  );
  router.go(AppRoutes.pinForgot, extra: _phone);
  await t.pump();
  return router;
}

// ── M-10f setup ──────────────────────────────────────────────────────────────

Future<void> _pumpPhoneChange(WidgetTester t) async {
  t.view.physicalSize = _size;
  t.view.devicePixelRatio = _dpr;
  addTearDown(t.view.reset);

  final clock = FakeClock(t0);
  final container = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(clock),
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
        FakeAuthRepository(() => clock.now)..seedRegistered(_phone),
      ),
      localPinStoreProvider.overrideWithValue(MemoryLocalPinStore()),
      pinGateStoreProvider.overrideWithValue(MemoryPinGateStore()),
      loginOnlineProvider.overrideWithValue(true),
    ],
  );
  addTearDown(container.dispose);
  await container.read(authControllerProvider.future);

  final router = GoRouter(
    initialLocation: AppRoutes.phoneChange,
    routes: [
      GoRoute(
        path: AppRoutes.phoneChange,
        builder: (_, _) => const PhoneChangePage(),
      ),
      GoRoute(path: AppRoutes.settings, builder: (_, _) => _stub('SETTINGS')),
    ],
  );
  addTearDown(router.dispose);

  await t.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
      ),
    ),
  );
  await t.pump();
}

Future<void> _drain(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump();
  }
}

// ── Goldens ───────────────────────────────────────────────────────────────────

void main() {
  setUpAll(loadAuthGoldenFonts);

  // ── M-10e ──────────────────────────────────────────────────────────────────

  testWidgets('golden M-10e: bước 1 – giới thiệu', (t) async {
    await _pumpForgotPin(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10e_step1_info.png'),
    );
    await unmount(t);
  });

  testWidgets('golden M-10e: bước 2 – nhập mã', (t) async {
    await _pumpForgotPin(t);
    await t.tap(find.text('Gửi mã xác nhận'));
    await _drain(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10e_step2_otp.png'),
    );
    await unmount(t);
  });

  testWidgets('golden M-10e: bước 2 – mã sai (ô đỏ)', (t) async {
    await _pumpForgotPin(t);
    await t.tap(find.text('Gửi mã xác nhận'));
    await _drain(t);
    // Nhập mã sai rồi submit PIN để backend từ chối.
    await tapKeys(t, '111111');
    await _drain(t);
    // Nhập PIN mạnh × 2 để trigger submit.
    for (final d in '246813'.split('')) {
      await t.tap(find.byKey(ValueKey('numpad-$d')));
      await t.pump();
    }
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byKey(const ValueKey('pin-confirm-boxes')));
    await t.pump();
    for (final d in '246813'.split('')) {
      await t.tap(find.byKey(ValueKey('numpad-$d')));
      await t.pump();
    }
    await _drain(t);
    // Lúc này ở bước 2, ô đỏ, timer flash đang chạy.
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10e_step2_wrong.png'),
    );
    // Drain timer trước khi dispose.
    await t.pump(const Duration(milliseconds: 700));
    await unmount(t);
  });

  testWidgets('golden M-10e: bước 3 – đặt PIN mới', (t) async {
    await _pumpForgotPin(t);
    await t.tap(find.text('Gửi mã xác nhận'));
    await _drain(t);
    await tapKeys(t, FakeAuthRepository.fakeOtp);
    await _drain(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10e_step3_pin.png'),
    );
    await unmount(t);
  });

  testWidgets('golden M-10e: bước 3 – PIN yếu', (t) async {
    await _pumpForgotPin(t);
    await t.tap(find.text('Gửi mã xác nhận'));
    await _drain(t);
    await tapKeys(t, FakeAuthRepository.fakeOtp);
    await _drain(t);
    for (final d in '123456'.split('')) {
      await t.tap(find.byKey(ValueKey('numpad-$d')));
      await t.pump();
    }
    await t.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10e_step3_weak.png'),
    );
    await unmount(t);
  });

  // ── M-10f ──────────────────────────────────────────────────────────────────

  testWidgets('golden M-10f: bước 2 – form rỗng', (t) async {
    await _pumpPhoneChange(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10f_step2_empty.png'),
    );
    await unmount(t);
  });

  testWidgets('golden M-10f: bước 2 – form điền đủ', (t) async {
    await _pumpPhoneChange(t);
    await t.enterText(find.byKey(const ValueKey('field-new-phone')), _newPhone);
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-new-phone-confirm')),
      _newPhone,
    );
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-current-pin')),
      FakeAuthRepository.fakePin,
    );
    await t.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10f_step2_filled.png'),
    );
    await unmount(t);
  });

  testWidgets('golden M-10f: bước 2 – lỗi PIN sai', (t) async {
    await _pumpPhoneChange(t);
    await t.enterText(find.byKey(const ValueKey('field-new-phone')), _newPhone);
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-new-phone-confirm')),
      _newPhone,
    );
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-current-pin')),
      '111112',
    );
    await t.pump();
    await t.tap(find.text('Gửi mã đến số mới'));
    await _drain(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10f_step2_pin_error.png'),
    );
    await unmount(t);
  });

  testWidgets('golden M-10f: bước 3 – nhập mã', (t) async {
    await _pumpPhoneChange(t);
    await t.enterText(find.byKey(const ValueKey('field-new-phone')), _newPhone);
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-new-phone-confirm')),
      _newPhone,
    );
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-current-pin')),
      FakeAuthRepository.fakePin,
    );
    await t.pump();
    await t.tap(find.text('Gửi mã đến số mới'));
    await _drain(t);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10f_step3_otp.png'),
    );
    await unmount(t);
  });

  testWidgets('golden M-10f: bước 3 – gõ 3 số', (t) async {
    await _pumpPhoneChange(t);
    await t.enterText(find.byKey(const ValueKey('field-new-phone')), _newPhone);
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-new-phone-confirm')),
      _newPhone,
    );
    await t.pump();
    await t.enterText(
      find.byKey(const ValueKey('field-current-pin')),
      FakeAuthRepository.fakePin,
    );
    await t.pump();
    await t.tap(find.text('Gửi mã đến số mới'));
    await _drain(t);
    await tapKeys(t, '123');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10f_step3_typing.png'),
    );
    await unmount(t);
  });
}
