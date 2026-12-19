import 'package:dt13_pos/features/auth/data/fake_account_store.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sau khi nhập đúng OTP, đi đâu tiếp phụ thuộc số đã có tài khoản chưa:
/// - số đã đăng ký + đã thiết lập hộ → vào thẳng trang chủ;
/// - số đã đăng ký, chưa thiết lập hộ → onboarding;
/// - số chưa đăng ký → màn đăng ký.
void main() {
  const otp = FakeAuthRepository.fakeOtp;
  const phone = '0911111111';
  const goodPin = '135790';
  final now = DateTime.utc(2026, 1, 1);
  FakeAuthRepository repo([FakeAccountStore? store]) =>
      FakeAuthRepository(() => now, store: store);

  Future<AuthSession> register(
    FakeAuthRepository r, {
    String pin = goodPin,
  }) async {
    final v = await r.verifyOtp(phone: phone, otp: otp);
    return r.register(
      phone: phone,
      fullName: 'Lan',
      acceptedTermsAt: now,
      verificationToken: v.session.accessToken,
      pin: pin,
    );
  }

  test('số lạ → isNewUser = true (đi đăng ký)', () async {
    final r = await repo().verifyOtp(phone: '0922222222', otp: otp);
    expect(r.isNewUser, isTrue);
    expect(r.session.user.householdSetupDone, isFalse);
  });

  test('số đã đăng ký → isNewUser = false (không qua đăng ký)', () async {
    final r = repo()..seedRegistered(phone);
    final res = await r.verifyOtp(phone: phone, otp: otp);
    expect(res.isNewUser, isFalse);
  });

  test('đã đăng ký + đã thiết lập hộ → vào thẳng trang chủ', () async {
    final r = repo()..seedRegistered(phone, setupDone: true);
    final res = await r.verifyOtp(phone: phone, otp: otp);
    expect(res.isNewUser, isFalse);
    expect(res.session.user.householdSetupDone, isTrue);
  });

  test('đã đăng ký nhưng chưa thiết lập hộ → còn onboarding', () async {
    final r = repo()..seedRegistered(phone);
    final res = await r.verifyOtp(phone: phone, otp: otp);
    expect(res.session.user.householdSetupDone, isFalse);
  });

  test('tài khoản demo là số 0901234567', () {
    expect(FakeAuthRepository.demoPhone, '0901234567');
  });

  group('lưu tài khoản qua kho (tắt/mở lại app)', () {
    test('số đã đăng ký vẫn được nhớ sau khi dựng lại repo', () async {
      final store = MemoryFakeAccountStore();
      final first = repo(store);
      await register(first);

      // "Mở lại app": repo mới, cùng kho.
      final second = repo(store);
      final res = await second.verifyOtp(phone: phone, otp: otp);
      expect(res.isNewUser, isFalse, reason: 'không bị đẩy sang đăng ký');
      expect(res.session.user.fullName, 'Lan');
      expect(second.pinOf(phone), goodPin);
    });

    test(
      'đăng ký xong, chưa thiết lập hộ → đăng nhập lại vào onboarding',
      () async {
        final store = MemoryFakeAccountStore();
        await register(repo(store));
        final res = await repo(store).verifyOtp(phone: phone, otp: otp);
        expect(res.session.user.householdSetupDone, isFalse);
      },
    );

    test('thiết lập hộ xong → đăng nhập lại vào thẳng trang chủ', () async {
      final store = MemoryFakeAccountStore();
      final first = repo(store);
      final session = await register(first);
      await first.markHouseholdSetupDone(session);

      final res = await repo(store).verifyOtp(phone: phone, otp: otp);
      expect(res.isNewUser, isFalse);
      expect(res.session.user.householdSetupDone, isTrue);
    });

    test('đăng ký trùng số đã lưu → PhoneExists', () async {
      final store = MemoryFakeAccountStore();
      await register(repo(store));
      expect(
        repo(store).requestOtp(phone, purpose: OtpPurpose.register),
        throwsA(isA<PhoneExists>()),
      );
    });
  });

  group('register có PIN', () {
    test('PIN yếu bị từ chối, chưa tạo tài khoản', () async {
      final r = repo();
      await expectLater(register(r, pin: '123456'), throwsA(isA<PinWeak>()));
      expect(r.isRegistered(phone), isFalse);
    });

    test('PIN đã đặt khi đăng ký là PIN hiện tại', () async {
      final r = repo();
      await register(r);
      expect(r.pinOf(phone), goodPin);
    });
  });

  group('changePin', () {
    test('đúng PIN cũ → đổi được, PIN mới có hiệu lực và được lưu', () async {
      final store = MemoryFakeAccountStore();
      final r = repo(store);
      final session = await register(r);

      await r.changePin(session, currentPin: goodPin, newPin: '864209');
      expect(r.pinOf(phone), '864209');
      // Mở lại app: repo mới nạp kho khi có thao tác đầu tiên.
      final reopened = repo(store);
      await reopened.verifyOtp(phone: phone, otp: otp);
      expect(reopened.pinOf(phone), '864209');
    });

    test('sai PIN cũ → PinInvalid, PIN không đổi', () async {
      final r = repo();
      final session = await register(r);
      await expectLater(
        r.changePin(session, currentPin: '999111', newPin: '864209'),
        throwsA(isA<PinInvalid>()),
      );
      expect(r.pinOf(phone), goodPin);
    });

    test('PIN mới yếu → PinWeak', () async {
      final r = repo();
      final session = await register(r);
      await expectLater(
        r.changePin(session, currentPin: goodPin, newPin: '111111'),
        throwsA(isA<PinWeak>()),
      );
    });

    test('sai PIN cũ quá số lần → PinLocked', () async {
      final r = repo();
      final session = await register(r);
      Object? last;
      for (var i = 0; i < 10; i++) {
        try {
          await r.changePin(session, currentPin: '999111', newPin: '864209');
        } on AuthFailure catch (f) {
          last = f;
          if (f is PinLocked) break;
        }
      }
      expect(last, isA<PinLocked>());
    });
  });
}
