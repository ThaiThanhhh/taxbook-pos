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

    test('splash → đăng nhập', () {
      expect(authRedirect(out, '/splash'), '/login/phone');
    });

    test('route công khai → ở yên', () {
      for (final p in ['/login/phone', '/login/otp', '/register']) {
        expect(authRedirect(out, p), isNull, reason: p);
      }
    });

    test('route bảo mật → về đăng nhập', () {
      for (final p in ['/pos', '/history', '/settings']) {
        expect(authRedirect(out, p), '/login/phone', reason: p);
      }
    });
  });

  group('đã đăng nhập + chưa thiết lập hộ', () {
    final u = user(setupDone: false);
    final s = AuthSession(
      accessToken: 'a',
      refreshToken: 'r',
      expiresAt: t0.add(const Duration(hours: 1)),
      user: u,
    );
    final auth = AsyncData(AuthState.fromSession(s));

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
    final u = user(setupDone: true);
    final s = AuthSession(
      accessToken: 'a',
      refreshToken: 'r',
      expiresAt: t0.add(const Duration(hours: 1)),
      user: u,
    );
    final auth = AsyncData(AuthState.fromSession(s));

    test('splash/login → pos', () {
      expect(authRedirect(auth, '/splash'), '/pos');
      expect(authRedirect(auth, '/login/phone'), '/pos');
    });

    test('route bảo mật → ở yên', () {
      for (final p in ['/pos', '/history', '/settings']) {
        expect(authRedirect(auth, p), isNull, reason: p);
      }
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
      final auth = AsyncData(AuthState.fromSession(s, offlineGrace: true));

      expect(authRedirect(auth, '/splash'), '/pos');
      expect(authRedirect(auth, '/pos'), isNull);
    });
  });
}
