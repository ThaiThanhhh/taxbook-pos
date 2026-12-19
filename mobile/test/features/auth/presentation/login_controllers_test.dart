import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_controller.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_controller.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';
import '../../../support/login_harness.dart';

const Duration _afterDebounce = Duration(milliseconds: 400);

Future<void> _wait([Duration d = _afterDebounce]) => Future<void>.delayed(d);

OtpController _otp(LoginHarness h) {
  h.container.listen(otpControllerProvider, (_, _) {});
  return h.container.read(otpControllerProvider.notifier);
}

OtpState _otpState(LoginHarness h) => h.container.read(otpControllerProvider);

void main() {
  group('PhoneController', () {
    test('gửi OK → codeSent, có mốc đếm ngược 60s và lưu challenge', () async {
      final h = LoginHarness();
      h.container.listen(phoneControllerProvider, (_, _) {});
      final c = h.container.read(phoneControllerProvider.notifier);
      '0901234567'.split('').forEach(c.addDigit);

      await c.submit();

      final status = h.container.read(phoneControllerProvider).status;
      expect(status, isA<LoginCodeSent>());
      final sent = status as LoginCodeSent;
      expect(sent.resendAt, t0.add(const Duration(seconds: 60)));
      expect(sent.expiresAt, t0.add(const Duration(seconds: 300)));
      expect(sent.phoneMasked, '090****567');
      expect(h.repo.requests, 1);
      expect(h.container.read(loginChallengeProvider)?.phone, '0901234567');
    });

    test('số sai hoặc mất mạng → không gọi API', () async {
      final h = LoginHarness(online: false);
      h.container.listen(phoneControllerProvider, (_, _) {});
      final c = h.container.read(phoneControllerProvider.notifier);
      '0201234567'.split('').forEach(c.addDigit);
      await c.submit();
      expect(h.repo.requests, 0);

      // Số đúng nhưng mất mạng.
      final h2 = LoginHarness(online: false);
      h2.container.listen(phoneControllerProvider, (_, _) {});
      final c2 = h2.container.read(phoneControllerProvider.notifier);
      '0901234567'.split('').forEach(c2.addDigit);
      await c2.submit();
      expect(h2.repo.requests, 0);
      expect(
        h2.container.read(phoneControllerProvider).status,
        isA<LoginInitial>(),
      );
    });

    test('RateLimited → failure kèm mốc chờ, khóa nút gửi', () async {
      final h = LoginHarness();
      h.repo.requestFailure = const RateLimited(
        retryAfter: Duration(seconds: 90),
      );
      h.container.listen(phoneControllerProvider, (_, _) {});
      final c = h.container.read(phoneControllerProvider.notifier);
      '0901234567'.split('').forEach(c.addDigit);

      await c.submit();
      final s = h.container.read(phoneControllerProvider);
      expect(s.status, isA<LoginFailure>());
      expect(s.retryAt, t0.add(const Duration(seconds: 90)));
      expect(s.isRateLimited, isTrue);

      await c.submit(); // bị chặn, không gọi thêm
      expect(h.repo.requests, 1);

      c.rateLimitElapsed();
      expect(h.container.read(phoneControllerProvider).isRateLimited, isFalse);
    });

    test('numpad: tối đa 10 số, ⌫ xóa lùi', () {
      final h = LoginHarness();
      h.container.listen(phoneControllerProvider, (_, _) {});
      final c = h.container.read(phoneControllerProvider.notifier);
      '09012345678'.split('').forEach(c.addDigit);
      expect(h.container.read(phoneControllerProvider).digits.length, 10);
      c.backspace();
      expect(h.container.read(phoneControllerProvider).digits, '090123456');
    });
  });

  group('OtpController', () {
    test(
      'số lạ (login) → isNewUser=true, chuyển /register, KHÔNG ghi phiên',
      () async {
        final h = LoginHarness();
        h.seedChallenge();
        final c = _otp(h);

        c.setCode('123456');
        await _wait();

        expect(h.repo.verifies, 1);
        // Số chưa đăng ký: không ghi session giả vào máy; guard không bị kẹt
        // ở onboarding khi người dùng tắt app trước khi hoàn tất đăng ký.
        expect(h.store.saves, 0, reason: 'số chưa đăng ký: không ghi phiên');
        expect(h.store.current, isNull);
        expect(h.haptics, 1);
        final s = _otpState(h);
        expect(s.status, isA<LoginVerified>());
        expect((s.status as LoginVerified).isNewUser, isTrue);
        expect(s.code, isEmpty, reason: 'không giữ OTP sau khi verify');
        expect(h.container.read(loginChallengeProvider), isNull);
      },
    );

    test('tài khoản cũ → kích hoạt phiên để router chọn màn kế', () async {
      final h = LoginHarness();
      // Đã có tài khoản số này.
      h.repo.seedRegistered('0901234567');
      await h.container.read(authControllerProvider.future);
      expect(h.container.read(authControllerProvider).value?.isSignedIn, false);

      h.seedChallenge();
      final c = _otp(h);
      c.setCode('123456');
      await _wait();

      expect((_otpState(h).status as LoginVerified).isNewUser, isFalse);
      final auth = h.container.read(authControllerProvider).value;
      expect(auth?.isSignedIn, isTrue);
      expect(auth?.user?.phone, '0901234567');
    });

    test(
      'sai mã → OtpInvalid, ô đỏ 600ms rồi tự xóa, rung mạnh 1 lần',
      () async {
        final h = LoginHarness();
        h.seedChallenge();
        final c = _otp(h);

        c.setCode('111111');
        await _wait();

        var s = _otpState(h);
        expect((s.status as LoginFailure).failure, isA<OtpInvalid>());
        expect(s.flashing, isTrue);
        expect(s.code, '111111');
        expect(s.guard.left, 2);
        expect(h.errorHaptics, 1);

        await _wait(const Duration(milliseconds: 700));
        s = _otpState(h);
        expect(s.code, isEmpty);
        expect(s.flashing, isFalse);
        expect(h.store.saves, 0);
        expect(h.haptics, 0);
      },
    );

    test(
      'auto-submit chỉ gọi API 1 lần dù nhập nhanh / dán nhiều lần',
      () async {
        final h = LoginHarness(latency: const Duration(milliseconds: 100));
        h.seedChallenge();
        final c = _otp(h);

        // Gõ từng số thật nhanh, rồi dán đè liên tiếp, rồi bấm ✓ tay.
        '123456'.split('').forEach(c.addDigit);
        c.setCode('123456');
        c.setCode('123456');
        c.setCode('12 34 56');
        final manual = c.submit();
        await manual;
        await _wait(const Duration(milliseconds: 600));

        // Số chưa đăng ký → isNewUser=true → chuyển /register, không ghi phiên.
        // Mục tiêu test: dù nhập nhanh / dán nhiều lần, API chỉ gọi 1 lần.
        expect(h.repo.verifies, 1);
        expect(h.store.saves, 0, reason: 'số chưa đăng ký: không ghi phiên');
      },
    );

    test('dán chuỗi dài / có ký tự lạ → lấy 6 số đầu, bỏ chữ', () async {
      final h = LoginHarness();
      h.seedChallenge();
      final c = _otp(h);

      c.setCode('Mã của bạn: 12-34-56-78');
      expect(_otpState(h).code, '123456');
      await _wait();
    });

    test('chưa đủ 6 số thì không tự gửi', () async {
      final h = LoginHarness();
      h.seedChallenge();
      final c = _otp(h);

      c.setCode('12345');
      await _wait();
      expect(h.repo.verifies, 0);
      await c.submit();
      expect(h.repo.verifies, 0);
    });

    test('⌫ xóa lùi từng số và hủy tự gửi đang chờ', () async {
      final h = LoginHarness();
      h.seedChallenge();
      final c = _otp(h);

      c.setCode('123456');
      c.backspace();
      expect(_otpState(h).code, '12345');
      await _wait();
      expect(h.repo.verifies, 0, reason: 'đã xóa bớt trước khi hết 300ms');
    });

    test('mất mạng → không gửi', () async {
      final h = LoginHarness(online: false);
      h.seedChallenge();
      final c = _otp(h);

      c.setCode('123456');
      await _wait();
      expect(h.repo.verifies, 0);
    });

    test('bấm Gửi lại trước giờ → bị chặn, không gọi API', () async {
      final h = LoginHarness();
      h.seedChallenge();
      final c = _otp(h);

      expect(_otpState(h).canResend(h.clock.now), isFalse);
      h.clock.now = t0.add(const Duration(seconds: 59));
      expect(await c.resend(), isFalse);
      expect(h.repo.requests, 0);
    });

    test('hết giờ → bật gửi lại; gửi lại → reset đếm 60s', () async {
      final h = LoginHarness();
      h.seedChallenge();
      final c = _otp(h);

      h.clock.now = t0.add(const Duration(seconds: 60));
      expect(_otpState(h).canResend(h.clock.now), isTrue);

      expect(await c.resend(), isTrue);
      expect(h.repo.requests, 1);
      final s = _otpState(h);
      expect(
        s.challenge.resendAt,
        h.clock.now.add(const Duration(seconds: 60)),
      );
      expect(s.canResend(h.clock.now), isFalse, reason: 'đếm lại từ đầu');
    });

    test('máy chủ báo hết hạn → cho gửi lại ngay dù chưa tới giờ', () {
      final h = LoginHarness();
      h.seedChallenge();
      _otp(h);

      final s = _otpState(h).copyWith(status: const LoginFailure(OtpExpired()));
      expect(s.isExpiredByServer, isTrue);
      expect(s.canResend(h.clock.now), isTrue);
    });
  });
}
