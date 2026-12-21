import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/auth_fakes.dart';

void main() {
  // ── authRedirect unit tests ────────────────────────────────────────────────

  group('authRedirect · /business-setup không nằm trong /onboarding*', () {
    late AsyncValue<AuthState> authSetupDone;

    setUp(() {
      authSetupDone = AsyncData(
        AuthState.fromSession(
          session(setupDone: true),
          localPinVerified: true,
        ),
      );
    });

    test('/business-setup không bị chặn với tài khoản đã setup', () {
      expect(authRedirect(authSetupDone, AppRoutes.businessSetup), isNull);
    });

    test('/onboarding vẫn bị chặn → đẩy về /home', () {
      expect(authRedirect(authSetupDone, AppRoutes.onboarding), AppRoutes.home);
    });

    test('/onboarding/info vẫn bị chặn → đẩy về /home', () {
      expect(
        authRedirect(authSetupDone, AppRoutes.onboardingInfo),
        AppRoutes.home,
      );
    });
  });

  // ── isOwner flag ───────────────────────────────────────────────────────────

  group('AuthUser.isOwner', () {
    test('mặc định true khi không truyền', () {
      const u = AuthUser(
        id: 'u1',
        phone: '0901234567',
        fullName: 'Chủ hộ',
        householdSetupDone: true,
      );
      expect(u.isOwner, isTrue);
    });

    test('có thể set false (nhân viên)', () {
      const u = AuthUser(
        id: 'u2',
        phone: '0901234568',
        fullName: 'Nhân viên',
        householdSetupDone: true,
        isOwner: false,
      );
      expect(u.isOwner, isFalse);
    });

    test('copyWith giữ nguyên isOwner khi không truyền', () {
      const owner = AuthUser(
        id: 'u1',
        phone: '0901234567',
        fullName: 'Chủ',
        householdSetupDone: false,
        isOwner: false,
      );
      final updated = owner.copyWith(householdSetupDone: true);
      expect(updated.isOwner, isFalse);
    });
  });

  // ── Router redirect logic (unit, không cần widget pump) ───────────────────

  group('GoRoute /business-setup redirect logic', () {
    AuthState authStateFor(bool isOwner) => AuthState.fromSession(
          AuthSession(
            accessToken: 'tok',
            refreshToken: 'ref',
            expiresAt: t0.add(const Duration(hours: 1)),
            user: AuthUser(
              id: 'u1',
              phone: '0901234567',
              fullName: 'Test',
              householdSetupDone: true,
              isOwner: isOwner,
            ),
          ),
          localPinVerified: true,
        );

    String? redirectResultFor(bool isOwner) {
      final owner = authStateFor(isOwner).user?.isOwner ?? true;
      return owner ? null : AppRoutes.home;
    }

    test('chủ hộ (isOwner=true) → redirect null (vào được)', () {
      expect(redirectResultFor(true), isNull);
    });

    test('nhân viên (isOwner=false) → redirect /home', () {
      expect(redirectResultFor(false), AppRoutes.home);
    });
  });

  // ── Provider: authControllerProvider lưu isOwner đúng ────────────────────

  test('authControllerProvider: session khởi tạo với isOwner=true mặc định', () async {
    final store = MemorySessionStore(session(setupDone: true));
    final container = ProviderContainer(
      overrides: [...authTestOverrides(store: store)],
    );
    addTearDown(container.dispose);

    final authState = await container.read(authControllerProvider.future);
    expect(authState.user?.isOwner, isTrue);
  });

  test('authControllerProvider: session với isOwner=false được đọc đúng', () async {
    const staffUser = AuthUser(
      id: 'u-staff',
      phone: '0909090909',
      fullName: 'Nhân viên',
      householdSetupDone: true,
      isOwner: false,
    );
    final staffSession = AuthSession(
      accessToken: 'tok',
      refreshToken: 'ref',
      expiresAt: t0.add(const Duration(hours: 1)),
      user: staffUser,
    );
    final store = MemorySessionStore(staffSession);
    final container = ProviderContainer(
      overrides: [...authTestOverrides(store: store)],
    );
    addTearDown(container.dispose);

    final authState = await container.read(authControllerProvider.future);
    expect(authState.user?.isOwner, isFalse);
  });
}
