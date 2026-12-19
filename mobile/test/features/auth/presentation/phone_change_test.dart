import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/phone_change/phone_change_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';
import '../../../support/login_harness.dart';

// stub với Scaffold để ScaffoldMessenger có thể render SnackBar sau navigate.
Widget _stub(String label) => Scaffold(body: Center(child: Text(label)));

void main() {
  const myPhone = '0901234567';
  const newPhone = '0912345678';
  const otp = FakeAuthRepository.fakeOtp;
  const myPin = FakeAuthRepository.fakePin;
  const wrongPin = '111112'; // ≠ fakePin, không yếu

  Finder key(String k) => find.byKey(ValueKey(k));

  late FakeAuthRepository repo;

  // Drain async chain: fake repo + Riverpod state + ref.listen + GoRouter.
  Future<void> drain(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump();
    }
  }

  Future<void> buildApp(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final clock = FakeClock(t0);
    repo = FakeAuthRepository(() => clock.now)..seedRegistered(myPhone);
    // Token phải khớp 'fake-access-*' và 'fake-refresh-*' để
    // FakeAuthRepository._requireLive() pass.
    final store = MemorySessionStore(
      session(
        setupDone: true,
        access: 'fake-access-1',
        refresh: '${FakeAuthRepository.refreshPrefix}1',
      ),
    );
    final container = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(clock),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        sessionStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(repo),
        localPinStoreProvider.overrideWithValue(MemoryLocalPinStore()),
        pinGateStoreProvider.overrideWithValue(MemoryPinGateStore()),
        loginOnlineProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    // Chờ AuthController load phiên trước khi dựng widget.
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
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pump();
  }

  Future<void> fillForm(WidgetTester t, {String? pin}) async {
    await t.enterText(key('field-new-phone'), newPhone);
    await t.pump();
    await t.enterText(key('field-new-phone-confirm'), newPhone);
    await t.pump();
    await t.enterText(key('field-current-pin'), pin ?? myPin);
    await t.pump();
  }

  Future<void> goToOtp(WidgetTester t) async {
    await buildApp(t);
    await fillForm(t);
    await t.tap(find.text('Gửi mã đến số mới'));
    await drain(t);
    // Chắc chắn đã qua bước OTP.
    expect(find.text('Nhập mã xác nhận'), findsOneWidget);
  }

  group('M-10f · Đổi số điện thoại', () {
    group('Bước 2 – form nhập số mới', () {
      testWidgets('thẻ số đã xác minh hiện', (t) async {
        await buildApp(t);
        expect(key('current-phone-card'), findsOneWidget);
        expect(key('warning-box'), findsOneWidget);
        expect(key('danger-note'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('thẻ xác minh màu successLight', (t) async {
        await buildApp(t);
        final card = t.widget<Container>(key('current-phone-card'));
        final deco = card.decoration! as BoxDecoration;
        expect(deco.color, AppColors.successLight);
        await unmount(t);
      });

      testWidgets('cảnh báo màu warningLight', (t) async {
        await buildApp(t);
        final box = t.widget<Container>(key('warning-box'));
        final deco = box.decoration! as BoxDecoration;
        expect(deco.color, AppColors.warningLight);
        await unmount(t);
      });

      testWidgets('ghi chú nguy hiểm màu errorLight', (t) async {
        await buildApp(t);
        final note = t.widget<Container>(key('danger-note'));
        final deco = note.decoration! as BoxDecoration;
        expect(deco.color, AppColors.errorLight);
        await unmount(t);
      });

      testWidgets('số mới = số cũ: báo lỗi ngay', (t) async {
        await buildApp(t);
        await t.enterText(key('field-new-phone'), myPhone);
        await t.pump();
        expect(find.text('Số mới phải khác số hiện tại'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('số nhập lại khác: báo lỗi', (t) async {
        await buildApp(t);
        await t.enterText(key('field-new-phone'), newPhone);
        await t.pump();
        await t.enterText(key('field-new-phone-confirm'), '0987654321');
        await t.pump();
        expect(find.text('Số nhập lại chưa khớp'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('PIN sai: báo lỗi, giảm lượt', (t) async {
        await buildApp(t);
        await fillForm(t, pin: wrongPin);
        await t.tap(find.text('Gửi mã đến số mới'));
        await drain(t);
        expect(find.textContaining('Mã PIN chưa đúng'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('PIN sai 5 lần → khóa 15 phút', (t) async {
        await buildApp(t);
        for (var i = 0; i < 5; i++) {
          await fillForm(t, pin: wrongPin);
          await t.tap(find.text('Gửi mã đến số mới'));
          await drain(t);
        }
        expect(key('pin-locked-text'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('PIN đúng → sang bước nhập mã', (t) async {
        await buildApp(t);
        await fillForm(t);
        await t.tap(find.text('Gửi mã đến số mới'));
        await drain(t);
        expect(find.text('Nhập mã xác nhận'), findsOneWidget);
        expect(find.byType(OtpBoxes), findsOneWidget);
        await unmount(t);
      });
    });

    group('Bước 3 – nhập mã', () {
      testWidgets('gõ đủ 6 số tự gửi và hiện toast', (t) async {
        await goToOtp(t);
        await tapKeys(t, otp);
        await drain(t);
        // Toast thành công (text SnackBar trên ScaffoldMessenger gốc).
        expect(find.text(PhoneChangePage.successText), findsWidgets);
        await unmount(t);
      });

      testWidgets('luồng đầy đủ: đổi xong → snackbar + /settings', (t) async {
        await goToOtp(t);
        await tapKeys(t, otp);
        await drain(t);
        expect(find.text(PhoneChangePage.successText), findsWidgets);
        expect(find.text('SETTINGS'), findsOneWidget);
        // Số đăng nhập đã đổi trong repo.
        expect(repo.isRegistered(newPhone), isTrue);
        expect(repo.isRegistered(myPhone), isFalse);
        await unmount(t);
      });

      testWidgets('mã sai → 6 ô đỏ', (t) async {
        await goToOtp(t);
        await tapKeys(t, '111111');
        await drain(t);
        final boxes = t.widget<OtpBoxes>(find.byType(OtpBoxes).first);
        expect(boxes.hasError, isTrue);
        // Chờ hết timer làm đỏ ô (600 ms) để không còn timer pending.
        await t.pump(const Duration(milliseconds: 700));
        await unmount(t);
      });

      testWidgets('← quay về form giữ nguyên số mới', (t) async {
        await goToOtp(t);
        await t.tap(find.byKey(const ValueKey('register-back')));
        await t.pump();
        expect(find.text('Đổi số điện thoại'), findsOneWidget);
        // Ô số mới vẫn còn.
        final f = t.widget<TextField>(key('field-new-phone'));
        expect(f.controller?.text, newPhone);
        await unmount(t);
      });
    });
  });
}
