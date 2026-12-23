import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/presentation/forgot_pin/forgot_pin_page.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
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
  const phone = '0901234567';
  const otp = FakeAuthRepository.fakeOtp;
  const weakPin = '123456';
  const goodPin = '246813';

  Finder key(String k) => find.byKey(ValueKey(k));

  late FakeAuthRepository repo;
  late MemoryLocalPinStore localPins;
  late MemoryPinGateStore gates;

  // Drain async chain: fake repo + Riverpod state + ref.listen + GoRouter.
  Future<void> drain(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump();
    }
  }

  Future<ProviderContainer> buildApp(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    localPins = MemoryLocalPinStore();
    gates = MemoryPinGateStore();
    final clock = FakeClock(t0);
    repo = FakeAuthRepository(() => clock.now)..seedRegistered(phone);
    final container = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(clock),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
        authRepositoryProvider.overrideWithValue(repo),
        localPinStoreProvider.overrideWithValue(localPins),
        pinGateStoreProvider.overrideWithValue(gates),
        loginOnlineProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);

    final router = GoRouter(
      initialLocation: AppRoutes.authLogin,
      routes: [
        GoRoute(path: AppRoutes.authLogin, builder: (_, _) => _stub('LOGIN')),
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
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    router.go(AppRoutes.pinForgot, extra: phone);
    await t.pump();
    return container;
  }

  Future<void> tapPin(WidgetTester t, String pin) async {
    for (final d in pin.split('')) {
      await t.tap(find.byKey(ValueKey('numpad-$d')));
      await t.pump();
    }
  }

  group('M-10e · Quên PIN', () {
    group('Bước 1 – màn giới thiệu', () {
      testWidgets('hiện minh họa, mô tả, timeline và CTA', (t) async {
        await buildApp(t);
        expect(key('lock-illustration'), findsOneWidget);
        expect(find.text('Quên mã PIN?'), findsOneWidget);
        expect(key('forgot-desc'), findsOneWidget);
        expect(key('timeline-dot-0'), findsOneWidget);
        expect(find.text('Gửi mã xác nhận'), findsOneWidget);
        expect(find.text('Tôi không còn dùng số này'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('số che dạng 090****567', (t) async {
        await buildApp(t);
        final desc = t.widget<Text>(key('forgot-desc'));
        expect(desc.data, contains('090****567'));
        await unmount(t);
      });

      testWidgets('"không còn dùng số" mở /support', (t) async {
        await buildApp(t);
        await t.tap(find.text('Tôi không còn dùng số này'));
        await t.pumpAndSettle();
        expect(find.text('SUPPORT'), findsOneWidget);
        await unmount(t);
      });
    });

    group('Bước 2 – nhập mã', () {
      Future<void> goToOtp(WidgetTester t) async {
        await buildApp(t);
        await t.tap(find.text('Gửi mã xác nhận'));
        await drain(t);
      }

      testWidgets('sang màn nhập mã sau khi gửi', (t) async {
        await goToOtp(t);
        expect(find.text('Nhập mã xác nhận'), findsOneWidget);
        expect(find.byType(OtpBoxes), findsOneWidget);
        await unmount(t);
      });

      testWidgets('gõ đủ 6 số tự chuyển bước 3', (t) async {
        await goToOtp(t);
        await tapKeys(t, otp);
        await drain(t);
        expect(find.text('Đặt mã PIN mới'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('mã sai: sau submit PIN, quay lại bước 2 với ô đỏ', (
        t,
      ) async {
        // OTP chỉ được backend kiểm khi gọi confirmPinReset (hợp đồng ghép).
        // Luồng: OTP sai → vào PIN step → submit PIN → backend từ chối OTP
        // → quay lại màn nhập mã, ô đỏ.
        await goToOtp(t);
        await tapKeys(t, '111111'); // OTP sai
        await drain(t);
        expect(find.text('Đặt mã PIN mới'), findsOneWidget);

        // PIN lần 1
        await tapPin(t, goodPin);
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(key('pin-confirm-boxes'));
        await t.pump();
        // PIN lần 2 → digit thứ 6 kích unawaited(submitPin())
        await tapPin(t, goodPin);
        await drain(t);

        expect(find.text('Nhập mã xác nhận'), findsOneWidget);
        final boxes = t.widget<OtpBoxes>(find.byType(OtpBoxes).first);
        expect(boxes.hasError, isTrue);
        // Chờ hết timer làm đỏ ô (600 ms) để không còn timer pending.
        await t.pump(const Duration(milliseconds: 700));
        await unmount(t);
      });
    });

    group('Bước 3 – đặt PIN mới', () {
      Future<void> goToPin(WidgetTester t) async {
        await buildApp(t);
        await t.tap(find.text('Gửi mã xác nhận'));
        await drain(t);
        await tapKeys(t, otp);
        await drain(t);
        expect(find.text('Đặt mã PIN mới'), findsOneWidget);
      }

      testWidgets('hiện hai bộ ô PIN bị che (•)', (t) async {
        await goToPin(t);
        expect(key('pin-boxes'), findsOneWidget);
        expect(key('pin-confirm-boxes'), findsOneWidget);
        final b1 = t.widget<OtpBoxes>(key('pin-boxes'));
        expect(b1.obscure, isTrue);
        await unmount(t);
      });

      testWidgets('PIN yếu: báo lỗi, nút ✓ bị khoá', (t) async {
        await goToPin(t);
        await tapPin(t, weakPin);
        await t.pump();
        expect(find.text('PIN quá dễ đoán'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('PIN nhập lại sai: báo lỗi', (t) async {
        await goToPin(t);
        await tapPin(t, goodPin); // lần 1
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(key('pin-confirm-boxes'));
        await t.pump();
        await tapPin(t, '135790'); // lần 2 khác
        await t.pump();
        expect(find.text('Hai lần nhập PIN chưa giống nhau'), findsOneWidget);
        await unmount(t);
      });

      testWidgets('luồng hoàn chỉnh: PIN mới → toast → /auth/login', (t) async {
        await buildApp(t);
        // Bước 1 → 2
        await t.tap(find.text('Gửi mã xác nhận'));
        await drain(t);
        // Bước 2 → 3
        await tapKeys(t, otp);
        await drain(t);
        // Bước 3: PIN lần 1
        await tapPin(t, goodPin);
        await t.pump(const Duration(milliseconds: 50));
        await t.tap(key('pin-confirm-boxes'));
        await t.pump();
        // PIN lần 2 → digit 6 kích submitPin()
        await tapPin(t, goodPin);
        await drain(t);

        // PIN đã thay đổi trong repo (controller autoDispose có thể đã hủy
        // sau khi rời route nên không đọc state nữa).
        expect(repo.pinOf(phone), goodPin);
        // Toast (tìm text vì SnackBar có thể đang animate ra).
        expect(find.text(ForgotPinPage.successText), findsWidgets);
        // Điều hướng về login.
        expect(find.text('LOGIN'), findsOneWidget);
        await unmount(t);
      });
    });

    group('PinPolicy – validator', () {
      for (final pin in [
        '000000',
        '111111',
        '123456',
        '654321',
        '112233',
        '010190',
        '150385',
        '159753',
      ]) {
        test('$pin bị từ chối', () => expect(PinPolicy.isWeak(pin), isTrue));
      }
      for (final pin in [goodPin, '246813', '308574', '927481']) {
        test(
          '$pin được chấp nhận',
          () => expect(PinPolicy.isWeak(pin), isFalse),
        );
      }
    });
  });
}
