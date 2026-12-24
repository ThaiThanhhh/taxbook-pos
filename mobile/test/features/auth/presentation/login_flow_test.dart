import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/login_harness.dart';

/// Luồng đầy đủ với FakeAuth (OTP 123456) qua router + guard thật của app.
void main() {
  testWidgets(
    'SĐT chưa đăng ký + mã 123456 → về màn đăng nhập, KHÔNG sang đăng ký',
    (tester) async {
      final h = LoginHarness();
      await pumpLoginApp(tester, h);

      await tapKeys(tester, '0901234567');
      await tester.tap(find.byKey(const ValueKey('numpad-action')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Nhập mã xác nhận'), findsOneWidget);
      expect(h.repo.requests, 1);

      // Đủ 6 số → không cần bấm ✓.
      await tapKeys(tester, '123456');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 500));

      expect(h.repo.verifies, 1);
      expect(h.haptics, 1);
      // Số chưa đăng ký: KHÔNG ghi session giả; người dùng phải hoàn tất
      // /register trước khi có phiên hợp lệ.
      expect(h.store.saves, 0, reason: 'số chưa đăng ký: không ghi phiên');
      expect(find.text('AUTH_REGISTER'), findsNothing);
      await unmount(tester);
    },
  );

  testWidgets('tắt mạng giữa chừng: không gửi; bật lại gửi được ngay', (
    tester,
  ) async {
    final h = LoginHarness();
    await pumpLoginApp(tester, h);
    await tapKeys(tester, '0901234567');

    h.setOnline(false);
    await tester.pump();
    expect(find.text('Cần có mạng để nhận mã'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('numpad-action')));
    await tester.pump();
    expect(h.repo.requests, 0);

    h.setOnline(true);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('numpad-action')));
    await tester.pump();
    await tester.pump();
    expect(h.repo.requests, 1);
    expect(find.text('Nhập mã xác nhận'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('số đã có tài khoản → phiên được kích hoạt (guard chọn màn)', (
    tester,
  ) async {
    final h = LoginHarness();
    h.repo.seedRegistered('0901234567');
    h.seedChallenge();
    await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
    await tester.pump();

    await tapKeys(tester, '123456');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 100));

    final AuthSession? saved = h.store.current;
    expect(saved?.user.phone, '0901234567');
    expect(h.container.read(authControllerProvider).value?.isSignedIn, isTrue);
    expect(h.container.read(loginChallengeProvider), isNull);
    await unmount(tester);
  });
}
