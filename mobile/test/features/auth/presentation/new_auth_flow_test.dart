// ignore_for_file: lines_longer_than_80_chars
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/login_harness.dart';

const String _phone = '0901234567';

/// PIN thử: không phải dãy dễ đoán (không tăng đều, không lặp, không là ngày).
const String _pin = '135790';

Finder _key(String k) => find.byKey(ValueKey(k));

/// Chờ async hoàn thành mà không dùng pumpAndSettle (OtpPage có countdown
/// timer chạy liên tục, pumpAndSettle không bao giờ settle).
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

/// Nhấn nút ✓ rồi chờ request async xong.
Future<void> _tapAction(WidgetTester tester) async {
  await tester.tap(_key('numpad-action'));
  await _settle(tester);
}

/// Nhập mã OTP 6 số rồi chờ verify xong (tự gửi).
Future<void> _enterOtp(WidgetTester tester, String code) async {
  await tapKeys(tester, code);
  await tester.pump(const Duration(milliseconds: 350));
  await _settle(tester);
}

/// Bấm hàng ô để chuyển con trỏ. Đủ số không tự nhảy.
Future<void> _focus(WidgetTester tester, String key) async {
  await tester.tap(_key(key));
  await tester.pump();
}

/// Cuộn đến widget rồi tap — tránh "widget off-screen" khi form dài.
Future<void> _scrollAndTap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
}

void main() {
  group('LoginPage: SĐT + PIN 1 lần', () {
    testWidgets('bố cục: tiêu đề, nhãn PIN, 6 ô PIN, phím xác nhận', (
      tester,
    ) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      expect(find.text('Đăng nhập'), findsOneWidget);
      expect(find.text('Mã PIN'), findsOneWidget);
      expect(_key('login-pin-boxes'), findsOneWidget);
      expect(_key('numpad-action'), findsOneWidget);
      expect(find.text('Quên mã PIN?'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('Quên mã PIN? → sang màn đặt lại PIN', (tester) async {
      final h = LoginHarness();
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      await tester.tap(find.byKey(const ValueKey('forgot-pin-link')));
      await _settle(tester);

      expect(find.text('FORGOT_PIN'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('SĐT hợp lệ + PIN (máy chưa có hash) → gửi OTP login', (
      tester,
    ) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      await tapKeys(tester, _phone);
      await _focus(tester, 'login-pin-boxes');
      await tapKeys(tester, _pin);
      await _tapAction(tester);

      expect(h.repo.requests, 1);
      expect(h.repo.purposes.single, OtpPurpose.login);
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('PIN khác hash đã lưu → lỗi inline, KHÔNG gửi OTP', (
      tester,
    ) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      await h.localPins.saveHash(_phone, PinHasher.hash(_pin));
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      await tapKeys(tester, _phone);
      await _focus(tester, 'login-pin-boxes');
      await tapKeys(tester, '975319'); // sai PIN
      await _tapAction(tester);

      expect(find.text('Mã PIN không đúng'), findsOneWidget);
      expect(h.repo.requests, 0);
      expect(h.errorHaptics, 1);
      await unmount(tester);
    });

    testWidgets('máy chưa lưu hash + OTP đúng → lưu hash, vào /home', (
      tester,
    ) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      await tapKeys(tester, _phone);
      await _focus(tester, 'login-pin-boxes');
      await tapKeys(tester, _pin);
      await _tapAction(tester);

      expect(find.text('Nhập mã xác nhận'), findsOneWidget);

      await _enterOtp(tester, '123456');

      expect(h.repo.verifies, 1);
      expect(h.store.saves, greaterThanOrEqualTo(1));
      expect(h.localPins.hashOf(_phone), PinHasher.hash(_pin));
      expect(
        find.text('HOME'),
        findsOneWidget,
        reason: 'đăng nhập xong → /home',
      );
      await unmount(tester);
    });

    testWidgets('hash đúng (khớp) + OTP đúng → vào /home', (tester) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      await h.localPins.saveHash(_phone, PinHasher.hash(_pin));
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      await tapKeys(tester, _phone);
      await _focus(tester, 'login-pin-boxes');
      await tapKeys(tester, _pin);
      await _tapAction(tester);

      expect(find.text('Nhập mã xác nhận'), findsOneWidget);

      await _enterOtp(tester, '123456');

      expect(find.text('HOME'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('AuthRegisterPage: SĐT + PIN×2', () {
    testWidgets('bố cục: 2 hàng ô PIN, nhãn, nút Tiếp tục', (tester) async {
      final h = LoginHarness();
      await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.authRegister,
        full: true,
      );

      expect(find.text('Đăng ký tài khoản'), findsOneWidget);
      expect(find.text('Mã PIN'), findsOneWidget);
      expect(find.text('Nhập lại mã PIN'), findsOneWidget);
      expect(_key('reg-pin-boxes'), findsOneWidget);
      expect(_key('reg-pin-confirm-boxes'), findsOneWidget);
      expect(_key('numpad-action'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('SĐT + PIN×2 khớp → gửi OTP register purpose', (tester) async {
      final h = LoginHarness();
      await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.authRegister,
        full: true,
      );

      await tapKeys(tester, '0912345678');
      await _focus(tester, 'reg-pin-boxes');
      await tapKeys(tester, _pin); // lần 1
      await _focus(tester, 'reg-pin-confirm-boxes');
      await tapKeys(tester, _pin); // lần 2
      await _tapAction(tester);

      expect(h.repo.requests, 1);
      expect(h.repo.purposes.single, OtpPurpose.register);
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('hai lần PIN khác nhau → lỗi, không gửi OTP', (tester) async {
      final h = LoginHarness();
      await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.authRegister,
        full: true,
      );

      await tapKeys(tester, '0912345678');
      await _focus(tester, 'reg-pin-boxes');
      await tapKeys(tester, _pin);
      await _focus(tester, 'reg-pin-confirm-boxes');
      await tapKeys(tester, '975319'); // sai lần 2
      await tester.pump();

      expect(find.text('Hai lần nhập PIN chưa giống nhau'), findsOneWidget);
      expect(h.repo.requests, 0);
      await unmount(tester);
    });

    testWidgets('PIN yếu → lỗi, không gửi OTP', (tester) async {
      final h = LoginHarness();
      await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.authRegister,
        full: true,
      );

      await tapKeys(tester, '0912345678');
      await _focus(tester, 'reg-pin-boxes');
      await tapKeys(tester, '123456'); // yếu
      await tester.pump();

      expect(find.text('PIN quá dễ đoán'), findsOneWidget);
      expect(h.repo.requests, 0);
      await unmount(tester);
    });

    testWidgets('OTP đúng → sang RegisterInfoPage, chưa tạo tài khoản', (
      tester,
    ) async {
      final h = LoginHarness();
      await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.authRegister,
        full: true,
      );

      await tapKeys(tester, '0912345678');
      await _focus(tester, 'reg-pin-boxes');
      await tapKeys(tester, _pin);
      await _focus(tester, 'reg-pin-confirm-boxes');
      await tapKeys(tester, _pin);
      await _tapAction(tester);

      expect(find.text('Nhập mã xác nhận'), findsOneWidget);

      await _enterOtp(tester, '123456');

      expect(find.text('Thông tin quán'), findsOneWidget);
      expect(h.repo.registers, isEmpty, reason: 'chưa submit form info');
      await unmount(tester);
    });
  });

  group('RegisterInfoPage: form cuối luồng đăng ký mới', () {
    // Form có 5 tile ngành + TermsRow vượt khung 390×844.
    // Dùng màn 390×1100 để toàn bộ form vừa viewport, tap không bị scroll chặn.
    const Size infoSize = Size(390, 1100);

    Future<void> goToInfo(WidgetTester tester, LoginHarness h) async {
      await pumpLoginApp(
        tester,
        h,
        location: AppRoutes.authRegister,
        full: true,
        size: infoSize,
      );
      await tapKeys(tester, '0912345678');
      await _focus(tester, 'reg-pin-boxes');
      await tapKeys(tester, _pin);
      await _focus(tester, 'reg-pin-confirm-boxes');
      await tapKeys(tester, _pin);
      await _tapAction(tester);
      await _enterOtp(tester, '123456');
      expect(find.text('Thông tin quán'), findsOneWidget);
    }

    testWidgets('bố cục: 3 ô, picker ngành, điều khoản, nút submit', (
      tester,
    ) async {
      final h = LoginHarness();
      await goToInfo(tester, h);

      expect(_key('field-fullname'), findsOneWidget);
      expect(_key('field-shopname'), findsOneWidget);
      await tester.ensureVisible(_key('field-address'));
      expect(_key('field-address'), findsOneWidget);
      await tester.ensureVisible(_key('industry-GOODS_DISTRIBUTION'));
      expect(_key('industry-GOODS_DISTRIBUTION'), findsOneWidget);
      await tester.ensureVisible(_key('terms-checkbox'));
      expect(_key('terms-checkbox'), findsOneWidget);
      await tester.ensureVisible(_key('register-info-submit'));
      expect(_key('register-info-submit'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('nút khóa cho đến khi đủ tên + tên quán + tick', (
      tester,
    ) async {
      final h = LoginHarness();
      await goToInfo(tester, h);

      await tester.ensureVisible(_key('register-info-submit'));
      Finder btn() => _key('register-info-submit');
      expect(tester.widget<FilledButton>(btn()).onPressed, isNull);

      await tester.enterText(_key('field-fullname'), 'Nguyễn Thị Lan');
      await tester.pump();
      expect(tester.widget<FilledButton>(btn()).onPressed, isNull);

      await tester.enterText(_key('field-shopname'), 'Quán bà Lan');
      await tester.pump();
      expect(tester.widget<FilledButton>(btn()).onPressed, isNull);

      await _scrollAndTap(tester, _key('terms-checkbox'));
      await tester.pump();
      expect(tester.widget<FilledButton>(btn()).onPressed, isNotNull);
      await unmount(tester);
    });

    testWidgets(
      'điền đủ + chọn ngành + submit → tạo tài khoản, lưu hash, /home',
      (tester) async {
        final h = LoginHarness();
        await goToInfo(tester, h);

        await tester.enterText(_key('field-fullname'), 'Nguyễn Thị Lan');
        await tester.enterText(_key('field-shopname'), 'Quán bà Lan');
        await tester.enterText(_key('field-address'), '12 Lê Lợi');
        await _scrollAndTap(tester, _key('industry-SERVICE'));
        await tester.pump();
        await _scrollAndTap(tester, _key('terms-checkbox'));
        await tester.pump();

        await tester.ensureVisible(_key('register-info-submit'));
        await tester.tap(_key('register-info-submit'));
        await _settle(tester);

        final call = h.repo.registers.single;
        expect(call.phone, '0912345678');
        expect(call.fullName, 'Nguyễn Thị Lan');
        expect(call.pin, _pin, reason: 'PIN truyền vào từ bước đăng ký');
        expect(h.localPins.hashOf('0912345678'), PinHasher.hash(_pin));
        expect(h.onboarding.savedSetup?.industry.code, 'SERVICE');
        expect(h.onboarding.savedSetup?.shopName, 'Quán bà Lan');
        expect(h.onboarding.markCalls, 1);
        expect(find.text('HOME'), findsOneWidget, reason: 'hoàn tất → /home');
        await unmount(tester);
      },
    );

    testWidgets('lỗi tạo tài khoản → hiện lỗi, thử lại được', (tester) async {
      final h = LoginHarness();
      await goToInfo(tester, h);
      h.repo.registerFailure = const Unknown();

      await tester.enterText(_key('field-fullname'), 'Nguyễn Thị Lan');
      await tester.enterText(_key('field-shopname'), 'Quán bà Lan');
      await _scrollAndTap(tester, _key('terms-checkbox'));
      await tester.pump();

      await tester.ensureVisible(_key('register-info-submit'));
      await tester.tap(_key('register-info-submit'));
      await _settle(tester);

      // Có lỗi hiện → nút còn trên màn, chưa đến /home.
      expect(_key('register-info-submit'), findsOneWidget);
      expect(find.text('HOME'), findsNothing);

      // Thử lại sau khi hết lỗi.
      h.repo.registerFailure = null;
      await tester.ensureVisible(_key('register-info-submit'));
      await tester.tap(_key('register-info-submit'));
      await _settle(tester);

      expect(find.text('HOME'), findsOneWidget);
      expect(h.repo.registers.length, 2);
      await unmount(tester);
    });
  });
}
