import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_controller.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_error_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';
import '../../../support/login_harness.dart';

const Duration _flash = Duration(milliseconds: 650);

Future<void> _wait([Duration d = _flash]) => Future<void>.delayed(d);

OtpController _otp(LoginHarness h) {
  h.container.listen(otpControllerProvider, (_, _) {});
  return h.container.read(otpControllerProvider.notifier);
}

OtpState _state(LoginHarness h) => h.container.read(otpControllerProvider);

/// Nhập một mã sai rồi đợi ô đỏ tự xóa (600 ms).
Future<void> _wrong(OtpController c, [String code = '111111']) async {
  c.setCode(code);
  await c.submit();
  await _wait();
}

void main() {
  group('Controller · sai mã / khóa', () {
    test('3 lần sai liên tiếp → khóa 10 phút; qua retryAt → mở khóa', () async {
      final h = LoginHarness()..seedChallenge();
      final c = _otp(h);

      await _wrong(c);
      expect(_state(h).guard.left, 2);
      expect(_state(h).isLocked(h.clock.now), isFalse);
      await _wrong(c);
      expect(_state(h).guard.left, 1);
      await _wrong(c);

      final s = _state(h);
      expect(h.repo.verifies, 3);
      expect(s.failure, isA<OtpLocked>());
      expect(s.guard.used, OtpPolicy.maxAttempts);
      expect(s.guard.retryAt, t0.add(OtpPolicy.lockDuration));
      expect(s.isLocked(h.clock.now), isTrue);
      expect(h.errorHaptics, 3);

      // Giờ giả lập qua mốc hết khóa → được thử lại.
      h.clock.now = t0.add(OtpPolicy.lockDuration + const Duration(seconds: 1));
      expect(_state(h).isLocked(h.clock.now), isFalse);
      c.unlockElapsed();
      expect(_state(h).guard, OtpGuard.empty);
      expect(_state(h).failure, isNull);
      expect(await h.guards.read('0901234567'), OtpGuard.empty);

      c.setCode('123456');
      await c.submit();
      expect(_state(h).status, isA<LoginVerified>());
    });

    test('đang khóa: không đường nào gọi API (gõ, dán, ✓, gửi lại)', () async {
      final h = LoginHarness()..seedChallenge();
      final c = _otp(h);
      for (var i = 0; i < 3; i++) {
        await _wrong(c);
      }
      expect(h.repo.verifies, 3);

      c.addDigit('1');
      c.setCode('123456');
      await c.submit();
      await _wait(const Duration(milliseconds: 400));
      h.clock.now = h.clock.now.add(const Duration(minutes: 2));
      final resent = await c.resend();

      expect(_state(h).code, isEmpty);
      expect(resent, isFalse);
      expect(h.repo.verifies, 3, reason: 'không brute-force quá 3 lần/khóa');
      expect(h.repo.requests, 0);
    });

    test(
      'kill app rồi mở lại trong lúc khóa → vẫn khóa, đếm còn đúng',
      () async {
        final h = LoginHarness()..seedChallenge();
        final c = _otp(h);
        for (var i = 0; i < 3; i++) {
          await _wrong(c);
        }
        final saved = await h.guards.read('0901234567');
        expect(saved.retryAt, t0.add(OtpPolicy.lockDuration));

        // "Mở lại app" sau 4 phút: harness mới, máy chủ giả MỚI (còn đủ lần
        // thử) nhưng dùng chung kho khóa và đồng hồ.
        h.clock.now = t0.add(const Duration(minutes: 4));
        final h2 = LoginHarness(guards: h.guards, clock: h.clock)
          ..seedChallenge();
        final c2 = _otp(h2);
        await _wait(const Duration(milliseconds: 20));

        final s = _state(h2);
        expect(s.isLocked(h2.clock.now), isTrue);
        expect(s.failure, isA<OtpLocked>());
        expect(
          s.guard.retryAt!.difference(h2.clock.now),
          const Duration(minutes: 6),
        );
        c2.setCode('123456');
        await c2.submit();
        expect(h2.repo.verifies, 0, reason: 'vẫn khóa dù máy chủ giả còn lượt');
      },
    );

    test('mở lại app sau khi hết khóa → dùng được, kho được dọn', () async {
      final h = LoginHarness()..seedChallenge();
      final c = _otp(h);
      for (var i = 0; i < 3; i++) {
        await _wrong(c);
      }
      h.clock.now = t0.add(const Duration(minutes: 11));
      final h2 = LoginHarness(guards: h.guards, clock: h.clock)
        ..seedChallenge();
      _otp(h2);
      await _wait(const Duration(milliseconds: 20));

      expect(_state(h2).isLocked(h2.clock.now), isFalse);
      expect(_state(h2).failure, isNull);
      expect(await h.guards.read('0901234567'), OtpGuard.empty);
    });

    test(
      'máy chủ báo 423 (khóa từ nơi khác) → khóa theo retryAt của họ',
      () async {
        final h = LoginHarness()..seedChallenge();
        h.repo.verifyFailure = OtpLocked(
          retryAt: t0.add(const Duration(minutes: 5)),
        );
        final c = _otp(h);
        c.setCode('123456');
        await c.submit();

        expect(_state(h).isLocked(h.clock.now), isTrue);
        expect(_state(h).guard.retryAt, t0.add(const Duration(minutes: 5)));
      },
    );

    test(
      'máy chủ thiếu số lần còn lại → app vẫn đếm, không cho thêm',
      () async {
        final h = LoginHarness()..seedChallenge();
        h.repo.verifyFailure = const OtpInvalid(remaining: 0);
        final c = _otp(h);
        c.setCode('111111');
        await c.submit();
        // remaining=0 từ máy chủ = hết lượt dù app mới đếm 1.
        expect(_state(h).guard.used, OtpPolicy.maxAttempts);
        expect(_state(h).isLocked(h.clock.now), isTrue);
      },
    );

    test(
      'không lộ SĐT có tồn tại: PhoneNotFound/PhoneExists = sai mã',
      () async {
        for (final f in <AuthFailure>[
          const PhoneNotFound(),
          const PhoneExists(),
        ]) {
          final h = LoginHarness()..seedChallenge();
          h.repo.verifyFailure = f;
          final c = _otp(h);
          c.setCode('123456');
          await c.submit();
          expect(_state(h).failure, isA<OtpInvalid>(), reason: '$f');
        }
      },
    );
  });

  group('Controller · hết hạn / gửi lại', () {
    test('410 → OtpExpired, ô xóa ngay, gửi lại được, đủ 3 lượt mới', () async {
      final h = LoginHarness()..seedChallenge();
      h.repo.verifyFailure = const OtpExpired();
      final c = _otp(h);
      c.setCode('123456');
      await c.submit();

      var s = _state(h);
      expect(s.isExpiredByServer, isTrue);
      expect(s.code, isEmpty);
      expect(s.flashing, isFalse);
      expect(s.canResend(h.clock.now), isTrue);

      h.repo.verifyFailure = null;
      expect(await c.resend(), isTrue);
      s = _state(h);
      expect(s.failure, isNull);
      expect(s.guard.left, OtpPolicy.maxAttempts);
    });

    test('gửi lại: số lượt thử đặt lại THEO máy chủ', () async {
      final h = LoginHarness()..seedChallenge();
      final c = _otp(h);
      await _wrong(c);
      await _wrong(c);
      expect(_state(h).guard.left, 1);

      h.clock.now = t0.add(const Duration(seconds: 61));
      expect(await c.resend(), isTrue);
      expect(_state(h).guard.left, 3); // máy chủ giả nói attemptsLeft = 3
      expect((await h.guards.read('0901234567')).used, 0);
    });

    test('gửi lại mà máy chủ không nói → KHÔNG tự cho thêm lượt', () async {
      final h = LoginHarness()..seedChallenge();
      h.repo.hideAttemptsLeft = true;
      final c = _otp(h);
      await _wrong(c);
      await _wrong(c);

      h.clock.now = t0.add(const Duration(seconds: 61));
      expect(await c.resend(), isTrue);
      expect(_state(h).guard.used, 2);
      expect(_state(h).guard.left, 1);
    });

    test('gửi lại trước giờ bị chặn; qua giờ thì được', () async {
      final h = LoginHarness()..seedChallenge();
      final c = _otp(h);
      expect(await c.resend(), isFalse);
      expect(h.repo.requests, 0);
      h.clock.now = t0.add(const Duration(seconds: 60));
      expect(await c.resend(), isTrue);
      expect(h.repo.requests, 1);
    });

    test('gọi điện đọc mã: chỉ khi bật cờ OTP_VOICE_ENABLED', () async {
      final off = LoginHarness()..seedChallenge();
      off.clock.now = t0.add(const Duration(seconds: 61));
      expect(await _otp(off).resend(channel: OtpChannel.voice), isFalse);
      expect(off.repo.requests, 0);

      final on = LoginHarness(voice: true)..seedChallenge();
      on.clock.now = t0.add(const Duration(seconds: 61));
      expect(await _otp(on).resend(channel: OtpChannel.voice), isTrue);
      expect(on.repo.channels, [OtpChannel.voice]);
    });

    test('đúng mã sau vài lần sai → xóa bộ đếm trong kho', () async {
      final h = LoginHarness()..seedChallenge();
      final c = _otp(h);
      await _wrong(c);
      expect((await h.guards.read('0901234567')).used, 1);

      c.setCode('123456');
      await c.submit();
      expect(_state(h).status, isA<LoginVerified>());
      expect(await h.guards.read('0901234567'), OtpGuard.empty);
    });
  });

  group('Giao diện M-10c', () {
    Future<void> enter(WidgetTester tester, String code) async {
      await tapKeys(tester, code);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }

    Future<void> settleFlash(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
    }

    Future<LoginHarness> open(WidgetTester tester, {bool voice = false}) async {
      final h = LoginHarness(voice: voice)..seedChallenge();
      await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
      await tester.pump();
      return h;
    }

    BoxDecoration box(WidgetTester tester, int i) {
      final c = tester.widget<Container>(
        find.descendant(
          of: find.byKey(ValueKey('otp-box-$i')),
          matching: find.byType(Container),
        ),
      );
      return c.decoration! as BoxDecoration;
    }

    Border border(BoxDecoration d) => d.border! as Border;

    bool digitEnabled(WidgetTester tester) =>
        tester.widget<InkWell>(find.byKey(const ValueKey('numpad-1'))).onTap !=
        null;

    testWidgets('sai mã: 6 ô đỏ, rung 1 lần, thông báo, 3 chấm, tự xóa', (
      tester,
    ) async {
      final h = await open(tester);
      final rest = tester.getTopLeft(find.byKey(const ValueKey('otp-box-0')));

      await enter(tester, '111111');
      for (var i = 0; i < 6; i++) {
        expect(box(tester, i).color, AppColors.errorLight);
        expect(border(box(tester, i)).top.color, AppColors.error);
        expect(border(box(tester, i)).top.width, 2);
      }
      expect(find.text('Mã không đúng'), findsOneWidget);
      expect(find.text('Bạn còn 2 lần thử'), findsOneWidget);
      expect(h.errorHaptics, 1);

      // Đang rung: ô lệch khỏi vị trí nghỉ.
      await tester.pump(const Duration(milliseconds: 25));
      final moved = tester.getTopLeft(find.byKey(const ValueKey('otp-box-0')));
      expect((moved.dx - rest.dx).abs(), greaterThan(1));
      expect(
        tester.state<OtpBoxesState>(find.byType(OtpBoxes)).shakes,
        1,
        reason: 'rung đúng 1 lần cho mỗi lần sai',
      );

      // 3 chấm: 1 đỏ (đã dùng), 2 xám (còn).
      Color dot(int i) =>
          (tester
                      .widget<Container>(
                        find.descendant(
                          of: find.byKey(ValueKey('attempt-dot-$i')),
                          matching: find.byType(Container),
                        ),
                      )
                      .decoration!
                  as BoxDecoration)
              .color!;
      expect(
        [dot(0), dot(1), dot(2)],
        [AppColors.error, AppColors.line, AppColors.line],
      );

      // Gõ lúc ô đang đỏ bị bỏ qua.
      await tester.tap(find.byKey(const ValueKey('numpad-1')));
      await tester.pump();
      expect(h.container.read(otpControllerProvider).code, '111111');

      // Sau 600 ms: ô tự xóa, ô đầu được focus; rung không chạy lại.
      await settleFlash(tester);
      expect(h.container.read(otpControllerProvider).code, isEmpty);
      expect(box(tester, 0).color, AppColors.surface);
      expect(border(box(tester, 0)).top.color, AppColors.primary);
      expect(tester.state<OtpBoxesState>(find.byType(OtpBoxes)).shakes, 1);
      await unmount(tester);
    });

    testWidgets('sai lần 2 → còn 1 lần; lần 3 → khóa, không còn gõ được', (
      tester,
    ) async {
      final h = await open(tester);
      await enter(tester, '111111');
      await settleFlash(tester);
      await enter(tester, '222222');
      expect(find.text('Bạn còn 1 lần thử'), findsOneWidget);
      await settleFlash(tester);
      expect(tester.state<OtpBoxesState>(find.byType(OtpBoxes)).shakes, 2);

      await enter(tester, '333333');
      await settleFlash(tester);

      expect(
        find.text('Bạn nhập sai quá 3 lần. Thử lại sau 10:00'),
        findsOneWidget,
      );
      expect(find.text('Đổi số điện thoại'), findsOneWidget);
      expect(digitEnabled(tester), isFalse);
      expect(
        tester
            .widget<InkWell>(find.byKey(const ValueKey('numpad-action')))
            .onTap,
        isNull,
      );

      // Không gõ, không gọi API thêm.
      await tester.tap(find.byKey(const ValueKey('numpad-1')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(h.repo.verifies, 3);

      // Đếm ngược theo giờ UTC.
      h.clock.now = t0.add(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Bạn nhập sai quá 3 lần. Thử lại sau 09:00'),
        findsOneWidget,
      );

      // Hết giờ → tự mở khóa, gõ lại được.
      h.clock.now = t0.add(const Duration(minutes: 10, seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byKey(const ValueKey('locked-text')), findsNothing);
      expect(digitEnabled(tester), isTrue);
      await unmount(tester);
    });

    testWidgets('khóa: nút "Đổi số điện thoại" vẫn dùng được', (tester) async {
      await open(tester);
      for (final code in ['111111', '222222', '333333']) {
        await enter(tester, code);
        await settleFlash(tester);
      }
      await tester.tap(find.text('Đổi số điện thoại'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Nhập số điện thoại'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('hết hạn: chữ warning + nút "Gửi mã mới" gửi lại được', (
      tester,
    ) async {
      final h = await open(tester);
      h.repo.verifyFailure = const OtpExpired();
      await enter(tester, '123456');

      expect(find.text('Mã đã hết hạn'), findsOneWidget);
      final text = tester.widget<Text>(find.text('Mã đã hết hạn'));
      expect(text.style!.color, AppColors.warning);
      expect(find.text('Mã không đúng'), findsNothing);
      expect(digitEnabled(tester), isFalse);
      expect(
        tester.getSize(find.byKey(const ValueKey('expired-resend'))).height,
        greaterThanOrEqualTo(48),
      );

      h.repo.verifyFailure = null;
      await tester.tap(find.byKey(const ValueKey('expired-resend')));
      await tester.pump();
      await tester.pump();
      expect(h.repo.requests, 1);
      expect(find.text('Mã đã hết hạn'), findsNothing);
      expect(digitEnabled(tester), isTrue);
      await unmount(tester);
    });

    testWidgets('hai thẻ gửi lại: SMS chính, gọi điện chỉ khi bật cờ', (
      tester,
    ) async {
      final h = await open(tester);
      h.clock.now = t0.add(const Duration(seconds: 61));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Gửi lại qua tin nhắn SMS'), findsOneWidget);
      expect(find.text('Gọi điện đọc mã'), findsNothing);
      expect(
        tester.getSize(find.byType(OtpResendCard).first).height,
        greaterThanOrEqualTo(48),
      );
      await unmount(tester);

      final v = await open(tester, voice: true);
      v.clock.now = t0.add(const Duration(seconds: 61));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.text('Gọi điện đọc mã'), findsOneWidget);
      await tester.tap(find.text('Gọi điện đọc mã'));
      await tester.pump();
      await tester.pump();
      expect(v.repo.channels, [OtpChannel.voice]);
      await unmount(tester);
    });

    testWidgets('"Cần giúp đỡ?" mở màn hỗ trợ', (tester) async {
      await open(tester);
      await tester.tap(find.text('Cần giúp đỡ?'));
      await tester.pump();
      await tester.pump();
      expect(find.text('SUPPORT'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('không có mã lỗi kỹ thuật trên màn', (tester) async {
      final h = await open(tester);
      h.repo.verifyFailure = const OtpExpired();
      await enter(tester, '123456');
      for (final banned in ['OTP_', '410', '423', '400', 'Exception', 'null']) {
        expect(find.textContaining(banned), findsNothing, reason: banned);
      }
      await unmount(tester);
    });
  });
}
