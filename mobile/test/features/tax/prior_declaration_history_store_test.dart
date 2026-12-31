import 'dart:convert';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:dt13_pos/features/tax/data/prior_declaration_history_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAuthController extends AuthController {
  _TestAuthController(this._initial);

  final AuthState _initial;

  @override
  Future<AuthState> build() async => _initial;

  void setAuth(AuthState next) {
    state = AsyncData(next);
  }
}

AuthState _signedIn({
  required String userId,
  required String householdId,
  String? loginId,
}) {
  return AuthState(
    user: AuthUser(
      id: userId,
      phone: '0900000001',
      fullName: 'Chủ hộ $userId',
      householdSetupDone: true,
    ),
    householdId: householdId,
    loginId: loginId ?? 'login-$userId',
    localPinVerified: true,
  );
}

SavedPriorDeclaration _sampleItem(String id, String label) {
  return SavedPriorDeclaration(
    id: id,
    periodLabel: label,
    startDate: '2026-01-01',
    endDate: '2026-03-31',
    totalRevenueVnd: 600000000,
    eligibleExpenseVnd: 200000000,
    vatDeclaredVnd: 6000000,
    pitDeclaredVnd: 3000000,
    declarationReference: 'TK-$label',
  );
}

void main() {
  const envA = AppEnv(
    flavor: Flavor.dev,
    apiBaseUrl: 'https://phase2-a.trycloudflare.com/api/v1',
    enableHttpLog: false,
  );
  const envB = AppEnv(
    flavor: Flavor.dev,
    apiBaseUrl: 'https://phase2-b.trycloudflare.com/api/v1',
    enableHttpLog: false,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'đăng xuất hộ A rồi đăng nhập hộ B trên cùng thiết bị cách ly hoàn toàn lịch sử kỳ thuế',
    () async {
      final authA = _signedIn(userId: 'user-a', householdId: 'hh-a');
      final authB = _signedIn(userId: 'user-b', householdId: 'hh-b');
      final authController = _TestAuthController(authA);

      final container = ProviderContainer(
        overrides: [
          appEnvProvider.overrideWithValue(envA),
          authControllerProvider.overrideWith(() => authController),
        ],
      );
      addTearDown(container.dispose);

      // Chờ phiên Hộ A sẵn sàng và lưu kỳ 2026-Q1.
      await container.read(authControllerProvider.future);
      expect(
        await container.read(priorDeclarationHistoryProvider.future),
        isEmpty,
      );

      container
          .read(priorDeclarationHistoryProvider.notifier)
          .record(_sampleItem('prior-a1', '2026-Q1'));
      await Future<void>.delayed(Duration.zero);
      expect(
        container
            .read(priorDeclarationHistoryProvider)
            .value
            ?.map((e) => e.periodLabel),
        ['2026-Q1'],
      );

      // Đăng xuất Hộ A -> danh sách kỳ lịch sử phải rỗng ngay lập tức.
      authController.setAuth(const AuthState.signedOut());
      expect(
        await container.read(priorDeclarationHistoryProvider.future),
        isEmpty,
      );

      // Đăng nhập Hộ B -> không được thấy dữ liệu của Hộ A.
      authController.setAuth(authB);
      expect(
        await container.read(priorDeclarationHistoryProvider.future),
        isEmpty,
      );

      // Hộ B lưu kỳ 2026-Q2.
      container
          .read(priorDeclarationHistoryProvider.notifier)
          .record(_sampleItem('prior-b1', '2026-Q2'));
      await Future<void>.delayed(Duration.zero);
      expect(
        container
            .read(priorDeclarationHistoryProvider)
            .value
            ?.map((e) => e.periodLabel),
        ['2026-Q2'],
      );

      // Đăng xuất Hộ B rồi quay lại Hộ A -> chỉ thấy 2026-Q1 của A, không lẫn 2026-Q2 của B.
      authController.setAuth(const AuthState.signedOut());
      expect(
        await container.read(priorDeclarationHistoryProvider.future),
        isEmpty,
      );
      authController.setAuth(authA);
      final restoredA = await container.read(
        priorDeclarationHistoryProvider.future,
      );
      expect(restoredA.map((e) => e.periodLabel), ['2026-Q1']);
    },
  );

  test(
    'tách biệt cache theo householdId và apiBaseUrl ngay cả khi trùng userId',
    () async {
      final authHh1 = _signedIn(userId: 'user-same', householdId: 'hh-1');
      final authHh2 = _signedIn(userId: 'user-same', householdId: 'hh-2');

      final container1 = ProviderContainer(
        overrides: [
          appEnvProvider.overrideWithValue(envA),
          authControllerProvider.overrideWith(
            () => _TestAuthController(authHh1),
          ),
        ],
      );
      addTearDown(container1.dispose);
      await container1.read(authControllerProvider.future);
      await container1.read(priorDeclarationHistoryProvider.future);
      container1
          .read(priorDeclarationHistoryProvider.notifier)
          .record(_sampleItem('id-1', '2026-Q1'));
      await Future<void>.delayed(Duration.zero);

      // Khác householdId -> không đọc cache của hh-1.
      final container2 = ProviderContainer(
        overrides: [
          appEnvProvider.overrideWithValue(envA),
          authControllerProvider.overrideWith(
            () => _TestAuthController(authHh2),
          ),
        ],
      );
      addTearDown(container2.dispose);
      await container2.read(authControllerProvider.future);
      expect(
        await container2.read(priorDeclarationHistoryProvider.future),
        isEmpty,
      );

      // Cùng userId + householdId nhưng khác apiBaseUrl -> không đọc cache của envA.
      final containerOtherEnv = ProviderContainer(
        overrides: [
          appEnvProvider.overrideWithValue(envB),
          authControllerProvider.overrideWith(
            () => _TestAuthController(authHh1),
          ),
        ],
      );
      addTearDown(containerOtherEnv.dispose);
      await containerOtherEnv.read(authControllerProvider.future);
      expect(
        await containerOtherEnv.read(priorDeclarationHistoryProvider.future),
        isEmpty,
      );
    },
  );

  test(
    'không đọc và tự dọn key cũ không scope prior_declarations_history_v1, đồng thời không ghi khi chưa đăng nhập',
    () async {
      SharedPreferences.setMockInitialValues({
        legacyPriorDeclarationHistoryKey: jsonEncode([
          _sampleItem('legacy-1', '2025-Q4').toJson(),
        ]),
      });

      final container = ProviderContainer(
        overrides: [
          appEnvProvider.overrideWithValue(envA),
          authControllerProvider.overrideWith(
            () => _TestAuthController(const AuthState.signedOut()),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(authControllerProvider.future);
      final items = await container.read(
        priorDeclarationHistoryProvider.future,
      );
      expect(items, isEmpty);

      // Gọi record khi đã đăng xuất phải bị bỏ qua và không ghi vào SharedPreferences.
      container
          .read(priorDeclarationHistoryProvider.notifier)
          .record(_sampleItem('ignored', '2026-Q1'));
      await Future<void>.delayed(Duration.zero);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(legacyPriorDeclarationHistoryKey), isFalse);
      expect(prefs.getKeys(), isEmpty);
    },
  );
}
