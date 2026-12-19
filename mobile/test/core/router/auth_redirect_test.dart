import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/auth_fakes.dart';

/// Hàm thuần; không cần widget, không cần Provider.
void main() {
  group('loading (AsyncLoading)', () {
    test('đang ở splash → ở lại splash', () {
      expect(authRedirect(const AsyncLoading(), '/splash'), isNull);
    });

    test('mở app từ deeplink → ép về splash chờ', () {
      expect(authRedirect(const AsyncLoading(), '/pos'), '/splash');
    });
  });

  group('lỗi (AsyncError)', () {
    final err = AsyncError<AuthState>(Exception('disk'), StackTrace.empty);

    test('đang ở splash → ở lại splash (Splash hiện nút thử lại)', () {
      expect(authRedirect(err, '/splash'), isNull);
    });

    test('path khác → ép về splash', () {
      expect(authRedirect(err, '/pos'), '/splash');
    });
  });

  group('chưa đăng nhập', () {
    const out = AsyncData(AuthState.signedOut());

    test('splash → welcome', () {
      expect(authRedirect(out, '/splash'), '/welcome');
    });

    test('route công khai → ở yên', () {
      for (final p in ['/welcome', '/login/phone', '/login/otp', '/register']) {
        expect(authRedirect(out, p), isNull, reason: p);
      }
    });

    test('route bảo mật → về welcome', () {
      for (final p in ['/pos', '/history', '/settings']) {
        expect(authRedirect(out, p), '/welcome', reason: p);
      }
    });
  });

  // Tạo state đã đăng nhập + đã xác nhận PIN thiết bị (luồng thông thường
  // sau khi đăng nhập OTP hoặc qua màn gate).
  AuthState signedIn(bool setupDone) {
    final u = user(setupDone: setupDone);
    final s = AuthSession(
      accessToken: 'a',
      refreshToken: 'r',
      expiresAt: t0.add(const Duration(hours: 1)),
      user: u,
    );
    return AuthState.fromSession(s, localPinVerified: true);
  }

  group('đã đăng nhập + chưa thiết lập hộ', () {
    late AsyncData<AuthState> auth;
    setUp(() => auth = AsyncData(signedIn(false)));

    test('splash/login → onboarding', () {
      expect(authRedirect(auth, '/splash'), '/onboarding');
      expect(authRedirect(auth, '/login/phone'), '/onboarding');
    });

    test('đang ở onboarding → ở yên', () {
      expect(authRedirect(auth, '/onboarding'), isNull);
      expect(authRedirect(auth, '/onboarding/info'), isNull);
      expect(authRedirect(auth, '/onboarding/done'), isNull);
    });

    test('route bảo mật khác onboarding → về onboarding', () {
      expect(authRedirect(auth, '/pos'), '/onboarding');
      expect(authRedirect(auth, '/settings'), '/onboarding');
    });
  });

  group('đã đăng nhập + đã thiết lập hộ', () {
    late AsyncData<AuthState> auth;
    setUp(() => auth = AsyncData(signedIn(true)));

    test('splash/login → home', () {
      expect(authRedirect(auth, '/splash'), '/home');
      expect(authRedirect(auth, '/login/phone'), '/home');
    });

    test('route bảo mật → ở yên', () {
      for (final p in ['/home', '/pos', '/history', '/settings']) {
        expect(authRedirect(auth, p), isNull, reason: p);
      }
    });

    test('còn đứng onboarding sau khi setup xong → /home', () {
      // Race sau đăng ký: activate+setupDone trong lúc location còn /onboarding.
      expect(authRedirect(auth, '/onboarding'), '/home');
      expect(authRedirect(auth, '/onboarding/info'), '/home');
      expect(authRedirect(auth, '/onboarding/done'), '/home');
    });
  });

  group('offlineGrace', () {
    test('token hết hạn nhưng offline → vào được /pos', () {
      final u = user(setupDone: true);
      final s = AuthSession(
        accessToken: 'a',
        refreshToken: 'r',
        expiresAt: t0.subtract(const Duration(hours: 1)),
        user: u,
      );
      final auth = AsyncData(
        AuthState.fromSession(s, offlineGrace: true, localPinVerified: true),
      );

      expect(authRedirect(auth, '/splash'), '/home');
      expect(authRedirect(auth, '/home'), isNull);
    });
  });

  group('PIN gate', () {
    test('đã đăng nhập nhưng PIN thiết bị chưa xác nhận → ép về /pin/gate', () {
      final u = user(setupDone: true);
      final s = AuthSession(
        accessToken: 'a',
        refreshToken: 'r',
        expiresAt: t0.add(const Duration(hours: 1)),
        user: u,
      );
      final auth = AsyncData(AuthState.fromSession(s, localPinVerified: false));
      expect(authRedirect(auth, '/pos'), '/pin/gate');
      expect(authRedirect(auth, '/home'), '/pin/gate');
      expect(authRedirect(auth, '/settings'), '/pin/gate');
      expect(authRedirect(auth, '/onboarding'), '/pin/gate');
    });

    test('đang ở /pin/gate → ở yên', () {
      final u = user(setupDone: true);
      final s = AuthSession(
        accessToken: 'a',
        refreshToken: 'r',
        expiresAt: t0.add(const Duration(hours: 1)),
        user: u,
      );
      final auth = AsyncData(AuthState.fromSession(s, localPinVerified: false));
      expect(authRedirect(auth, '/pin/gate'), isNull);
    });

    test('đang ở route công khai (đăng ký/quên PIN) → ở yên', () {
      final u = user(setupDone: true);
      final s = AuthSession(
        accessToken: 'a',
        refreshToken: 'r',
        expiresAt: t0.add(const Duration(hours: 1)),
        user: u,
      );
      final auth = AsyncData(AuthState.fromSession(s, localPinVerified: false));
      for (final p in ['/register', '/register/pin', '/pin/forgot']) {
        expect(authRedirect(auth, p), isNull, reason: p);
      }
    });
  });
}
