import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_controller.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/login_harness.dart';

BoxDecoration _box(WidgetTester tester, int i) {
  final c = tester.widget<Container>(
    find.descendant(
      of: find.byKey(ValueKey('otp-box-$i')),
      matching: find.byType(Container),
    ),
  );
  return c.decoration! as BoxDecoration;
}

Finder get _action => find.byKey(const ValueKey('numpad-action'));

bool _actionEnabled(WidgetTester tester) =>
    tester.widget<InkWell>(_action).onTap != null;

void main() {
  group('M-10a nhập SĐT', () {
    testWidgets('ban đầu: phím → khóa, nền line; gõ sai đầu số hiện lỗi', (
      tester,
    ) async {
      final h = LoginHarness();
      await pumpLoginApp(tester, h);

      expect(find.text('Nhập số điện thoại'), findsOneWidget);
      expect(find.text('Chúng tôi gửi mã xác nhận qua tin nhắn'), findsOne);
      expect(_actionEnabled(tester), isFalse);
      final bg = tester.widget<Material>(
        find.ancestor(of: _action, matching: find.byType(Material)).first,
      );
      expect(bg.color, AppColors.line);

      await tapKeys(tester, '2');
      expect(
        find.text('Số điện thoại gồm 10 số, bắt đầu bằng 0'),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('gõ đủ số hợp lệ → hiện nhóm 090 123 4567, phím → bật', (
      tester,
    ) async {
      final h = LoginHarness();
      await pumpLoginApp(tester, h);

      await tapKeys(tester, '0901234567');
      expect(find.text('090 123 4567'), findsOneWidget);
      expect(_actionEnabled(tester), isTrue);
      final bg = tester.widget<Material>(
        find.ancestor(of: _action, matching: find.byType(Material)).first,
      );
      expect(bg.color, AppColors.warning);

      // ⌫ xóa lùi → số chưa đủ → phím → tắt lại.
      await tester.tap(find.byKey(const ValueKey('numpad-back')));
      await tester.pump();
      expect(find.text('090 123 456'), findsOneWidget);
      expect(_actionEnabled(tester), isFalse);
      await unmount(tester);
    });

    testWidgets('mất mạng: banner + khóa phím →, bật lại dùng được ngay', (
      tester,
    ) async {
      final h = LoginHarness(online: false);
      await pumpLoginApp(tester, h);
      await tester.pump();

      expect(find.text('Cần có mạng để nhận mã'), findsOneWidget);
      await tapKeys(tester, '0901234567');
      expect(_actionEnabled(tester), isFalse);

      h.setOnline(true);
      await tester.pump();
      await tester.pump();
      expect(find.text('Cần có mạng để nhận mã'), findsNothing);
      expect(_actionEnabled(tester), isTrue);
      await unmount(tester);
    });

    testWidgets('đang gửi: phím → thành vòng xoay, numpad khóa', (
      tester,
    ) async {
      final h = LoginHarness(latency: const Duration(seconds: 1));
      await pumpLoginApp(tester, h);
      await tapKeys(tester, '0901234567');

      await tester.tap(_action);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(h.container.read(phoneControllerProvider).isSending, isTrue);

      await tester.tap(find.byKey(const ValueKey('numpad-1')));
      await tester.pump();
      expect(h.container.read(phoneControllerProvider).digits, '0901234567');

      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 100));
      // Xong → sang M-10b (con trỏ nháy chạy mãi nên không pumpAndSettle).
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      expect(find.text('Đã gửi tới 090****567 · '), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('link Đăng ký → /register, vùng chạm ≥ 48', (tester) async {
      final h = LoginHarness();
      await pumpLoginApp(tester, h);

      expect(tester.getSize(find.text('Đăng ký')).height, greaterThan(0));
      final btn = find.ancestor(
        of: find.text('Đăng ký'),
        matching: find.byType(TextButton),
      );
      expect(tester.getSize(btn).height, greaterThanOrEqualTo(48));
      await tester.tap(btn);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('AUTH_REGISTER'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('M-10b nhập mã xác nhận', () {
    testWidgets('numpad nhập đủ 6 số → ô tô đúng; ⌫ xóa lùi', (tester) async {
      // Mất mạng để tự gửi không chạy; chỉ kiểm tra việc tô ô.
      final h = LoginHarness(online: false)..seedChallenge();
      await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
      await tester.pump();

      // Rỗng: ô 0 đang nhập (viền primary 2), ô còn lại viền line.
      expect(_box(tester, 0).border!.top.color, AppColors.primary);
      expect(_box(tester, 0).border!.top.width, 2);
      expect(_box(tester, 1).border!.top.color, AppColors.line);
      expect(_box(tester, 1).color, AppColors.surface);

      await tapKeys(tester, '123');
      for (var i = 0; i < 3; i++) {
        expect(_box(tester, i).color, AppColors.primarySoft);
        expect(_box(tester, i).border!.top.color, AppColors.primary);
      }
      expect(_box(tester, 3).border!.top.width, 2, reason: 'ô đang nhập');
      expect(find.text('2'), findsWidgets);

      await tapKeys(tester, '456');
      for (var i = 0; i < 6; i++) {
        expect(_box(tester, i).color, AppColors.primarySoft, reason: '$i');
      }
      expect(h.container.read(otpControllerProvider).code, '123456');

      await tester.tap(find.byKey(const ValueKey('numpad-back')));
      await tester.pump();
      expect(h.container.read(otpControllerProvider).code, '12345');
      expect(_box(tester, 5).color, AppColors.surface);
      await unmount(tester);
    });

    testWidgets('chip đếm ngược → hết giờ hiện thẻ Gửi lại qua tin nhắn SMS', (
      tester,
    ) async {
      final h = LoginHarness()..seedChallenge();
      await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
      await tester.pump();

      expect(find.text('Đã gửi tới 090****567 · '), findsOneWidget);
      expect(find.text('Gửi lại sau 01:00'), findsOneWidget);
      expect(find.text('Gửi lại qua tin nhắn SMS'), findsNothing);

      h.clock.now = h.clock.now.add(const Duration(seconds: 15));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Gửi lại sau 00:45'), findsOneWidget);

      h.clock.now = h.clock.now.add(const Duration(seconds: 45));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Gửi lại qua tin nhắn SMS'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('đủ 6 số → tự gửi 1 lần, rung nhẹ, số mới → về đăng nhập', (
      tester,
    ) async {
      final h = LoginHarness()..seedChallenge();
      await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
      await tester.pump();

      await tapKeys(tester, '123456');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(h.repo.verifies, 1);
      expect(h.haptics, 1);
      expect(find.text('AUTH_REGISTER'), findsNothing);
      await unmount(tester);
    });

    testWidgets('sai mã → báo lỗi, ô được xóa để nhập lại', (tester) async {
      final h = LoginHarness()..seedChallenge();
      await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
      await tester.pump();

      await tapKeys(tester, '111111');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();

      expect(find.text('Mã không đúng'), findsOneWidget);
      expect(find.text('Bạn còn 2 lần thử'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      expect(h.container.read(otpControllerProvider).code, isEmpty);
      await unmount(tester);
    });

    testWidgets('mất mạng: banner, phím ✓ khóa, không gửi', (tester) async {
      final h = LoginHarness(online: false)..seedChallenge();
      await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
      await tester.pump();

      expect(find.text('Cần có mạng để xác nhận mã'), findsOneWidget);
      await tapKeys(tester, '123456');
      await tester.pump(const Duration(milliseconds: 400));
      expect(_actionEnabled(tester), isFalse);
      expect(h.repo.verifies, 0);
      await unmount(tester);
    });

    testWidgets('mở thẳng /login/otp khi chưa xin mã → còn ở nhập số', (
      tester,
    ) async {
      final h = LoginHarness();
      await pumpLoginApp(tester, h);
      expect(h.container.read(loginChallengeProvider), isNull);
      await unmount(tester);
    });
  });
}
