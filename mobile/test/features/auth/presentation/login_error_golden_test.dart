@Tags(['golden'])
library;

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';
import '../../../support/login_harness.dart';

/// Golden M-10c. Cập nhật:
/// flutter test --update-goldens test/features/auth/presentation/login_error_golden_test.dart
void main() {
  setUpAll(loadAuthGoldenFonts);

  Future<LoginHarness> open(WidgetTester tester) async {
    final h = LoginHarness()..seedChallenge();
    await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
    await tester.pump();
    return h;
  }

  Future<void> enter(WidgetTester tester, String code) async {
    await tapKeys(tester, code);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    // Qua thời gian rung (300 ms) nhưng chưa tới lúc ô tự xóa (600 ms).
    await tester.pump(const Duration(milliseconds: 310));
  }

  testWidgets('golden M-10c: sai mã (còn 2 lần)', (tester) async {
    await open(tester);
    await enter(tester, '111111');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10c_wrong.png'),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await unmount(tester);
  });

  testWidgets('golden M-10c: mã hết hạn', (tester) async {
    final h = await open(tester);
    h.repo.verifyFailure = const OtpExpired();
    await enter(tester, '123456');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10c_expired.png'),
    );
    await unmount(tester);
  });

  testWidgets('golden M-10c: bị khóa tạm', (tester) async {
    final h = await open(tester);
    h.repo.verifyFailure = OtpLocked(
      retryAt: t0.add(const Duration(minutes: 9, seconds: 48)),
    );
    await enter(tester, '123456');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10c_locked.png'),
    );
    await unmount(tester);
  });

  // Golden không tự kiểm màu; test này đảm bảo ảnh dùng đúng màu token.
  testWidgets(
    'màu token: lỗi dùng error/errorLight, khóa/hết hạn dùng warning',
    (tester) async {
      final h = await open(tester);
      h.repo.verifyFailure = const OtpExpired();
      await enter(tester, '123456');
      expect(
        tester.widget<Text>(find.text('Mã đã hết hạn')).style!.color,
        AppColors.warning,
      );
      await unmount(tester);

      final h2 = await open(tester);
      h2.repo.verifyFailure = OtpLocked(
        retryAt: t0.add(const Duration(minutes: 10)),
      );
      await enter(tester, '123456');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      final frame = tester.widget<Container>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('locked-text')),
              matching: find.byType(Container),
            )
            .first,
      );
      final d = frame.decoration! as BoxDecoration;
      expect(d.color, AppColors.warningLight);
      expect((d.border! as Border).top.color, AppColors.warning);
      await unmount(tester);
    },
  );
}
