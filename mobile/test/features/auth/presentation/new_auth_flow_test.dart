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

void main() {
  group('LoginPage: SĐT + PIN 1 lần', () {
    testWidgets('bố cục: tiêu đề, nhãn PIN, 6 ô PIN, phím xác nhận', (
      tester,
    ) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      h.repo.seedPin(_phone, _pin);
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
      h.repo.seedPin(_phone, _pin);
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
      h.repo.seedPin(_phone, _pin);
      await h.localPins.saveHash(_phone, PinHasher.hash(_pin));
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      await tapKeys(tester, _phone);
      await _focus(tester, 'login-pin-boxes');
      await tapKeys(tester, '975319'); // sai PIN
      await _tapAction(tester);

      expect(find.text('Chưa có tài khoản hoặc sai mã PIN'), findsOneWidget);
      expect(h.repo.requests, 0);
      expect(h.errorHaptics, 1);
      await unmount(tester);
    });

    testWidgets(
      'SĐT chưa đăng ký + PIN bất kỳ → ở lại màn, báo lỗi, không OTP',
      (tester) async {
        final h = LoginHarness();
        await pumpLoginApp(
          tester,
          h,
          location: AppRoutes.authLogin,
          full: true,
        );

        await tapKeys(tester, '0987654321');
        await _focus(tester, 'login-pin-boxes');
        await tapKeys(tester, _pin);
        await _tapAction(tester);
        await _settle(tester);

        expect(find.text('Chưa có tài khoản hoặc sai mã PIN'), findsOneWidget);
        expect(h.repo.requests, 0, reason: 'không gửi OTP');
        expect(find.text('Nhập mã xác nhận'), findsNothing);
        expect(find.text('AUTH_REGISTER'), findsNothing);
        await unmount(tester);
      },
    );

    testWidgets('SĐT đã đăng ký nhưng sai PIN → cùng thông báo, không OTP', (
      tester,
    ) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      h.repo.seedPin(_phone, _pin);
      h.repo.seedPin(_phone, '246810');
      await pumpLoginApp(tester, h, location: AppRoutes.authLogin, full: true);

      await tapKeys(tester, _phone);
      await _focus(tester, 'login-pin-boxes');
      await tapKeys(tester, _pin);
      await _tapAction(tester);
      await _settle(tester);

      expect(find.text('Chưa có tài khoản hoặc sai mã PIN'), findsOneWidget);
      expect(h.repo.requests, 0);
      await unmount(tester);
    });
    testWidgets('máy chưa lưu hash + OTP đúng → lưu hash, vào /home', (
      tester,
    ) async {
      final h = LoginHarness();
      h.repo.seedRegistered(_phone, setupDone: true);
      h.repo.seedPin(_phone, _pin);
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
      h.repo.seedPin(_phone, _pin);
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

      expect(find.text('Thông tin chủ hộ'), findsOneWidget);
      expect(h.repo.registers, isEmpty, reason: 'chưa submit form info');
      await unmount(tester);
    });
  });

  group('RegisterInfoPage: form cuối luồng đăng ký mới', () {
    // Màn cao hơn khung chuẩn để bàn phím số và form vừa viewport.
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
      expect(find.text('Thông tin chủ hộ'), findsOneWidget);
    }

    testWidgets('bố cục: chỉ 1 ô "Tên chủ hộ" + nút, không có ô khác', (
      tester,
    ) async {
      final h = LoginHarness();
      await goToInfo(tester, h);

      expect(_key('field-fullname'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(_key('field-shopname'), findsNothing);
      expect(_key('field-address'), findsNothing);
      expect(_key('terms-checkbox'), findsNothing);
      expect(_key('industry-SERVICE'), findsNothing);
      expect(_key('register-info-submit'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('nút khóa khi chưa nhập tên, mở khi đã nhập', (tester) async {
      final h = LoginHarness();
      await goToInfo(tester, h);

      Finder btn() => _key('register-info-submit');
      expect(tester.widget<FilledButton>(btn()).onPressed, isNull);

      await tester.enterText(_key('field-fullname'), '   ');
      await tester.pump();
      expect(tester.widget<FilledButton>(btn()).onPressed, isNull);

      await tester.enterText(_key('field-fullname'), 'Nguyễn Thị Lan');
      await tester.pump();
      expect(tester.widget<FilledButton>(btn()).onPressed, isNotNull);
      await unmount(tester);
    });

    testWidgets('nhập tên + submit → tạo tài khoản, lưu hash, sang thiết lập', (
      tester,
    ) async {
      final h = LoginHarness();
      await goToInfo(tester, h);

      await tester.enterText(_key('field-fullname'), 'Nguyễn Thị Lan');
      await tester.pump();
      await tester.tap(_key('register-info-submit'));
      await _settle(tester);

      final call = h.repo.registers.single;
      expect(call.phone, '0912345678');
      expect(call.fullName, 'Nguyễn Thị Lan');
      expect(call.pin, _pin, reason: 'PIN truyền vào từ bước đăng ký');
      expect(h.localPins.hashOf('0912345678'), PinHasher.hash(_pin));
      expect(h.onboarding.markCalls, 0, reason: 'chưa thiết lập xong');
      expect(
        find.text('ONBOARDING'),
        findsOneWidget,
        reason: 'đăng ký xong → Bắt đầu thiết lập, không vào thẳng Trang chủ',
      );
      expect(find.text('HOME'), findsNothing);
      await unmount(tester);
    });

    testWidgets('lỗi tạo tài khoản → hiện lỗi, thử lại được', (tester) async {
      final h = LoginHarness();
      await goToInfo(tester, h);
      h.repo.registerFailure = const Unknown();

      await tester.enterText(_key('field-fullname'), 'Nguyễn Thị Lan');
      await tester.pump();
      await tester.tap(_key('register-info-submit'));
      await _settle(tester);

      expect(_key('register-info-submit'), findsOneWidget);
      expect(find.text('ONBOARDING'), findsNothing);

      h.repo.registerFailure = null;
      await tester.tap(_key('register-info-submit'));
      await _settle(tester);

      expect(find.text('ONBOARDING'), findsOneWidget);
      expect(h.repo.registers.length, 2);
      await unmount(tester);
    });
  });
}
