@Tags(['golden'])
library;

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/login_harness.dart';

/// Golden M-10d. Cập nhật:
/// flutter test --update-goldens test/features/auth/presentation/register_golden_test.dart
void main() {
  setUpAll(loadAuthGoldenFonts);

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<LoginHarness> open(WidgetTester tester) async {
    final h = LoginHarness();
    await pumpLoginApp(tester, h, location: AppRoutes.register, full: true);
    return h;
  }

  Future<void> fill(WidgetTester tester) async {
    await tester.enterText(key('field-name'), 'Nguyễn Thị Lan');
    await tester.enterText(key('field-phone'), '0901234567');
    await tester.enterText(key('field-tax'), '0101234567');
    await tester.tap(key('terms-checkbox'));
    await tester.pump();
    // Bỏ focus để không có con trỏ nhấp nháy trong ảnh.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('golden M-10d: form đã điền, nút Tiếp tục bật', (tester) async {
    await open(tester);
    await fill(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10d_form.png'),
    );
    await tester.pump(const Duration(seconds: 1));
    await unmount(tester);
  });

  testWidgets('golden M-10d: form trống, nút khóa', (tester) async {
    await open(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10d_empty.png'),
    );
    await unmount(tester);
  });

  testWidgets('golden M-10d: số đã có tài khoản', (tester) async {
    final h = await open(tester);
    h.repo.seedRegistered('0901234567');
    await fill(tester);
    await tester.tap(key('register-cta'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10d_exists.png'),
    );
    await unmount(tester);
  });

  testWidgets('golden M-10d: bước 2/2 nhập mã', (tester) async {
    await open(tester);
    await fill(tester);
    await tester.tap(key('register-cta'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tapKeys(tester, '123');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10d_step2.png'),
    );
    await unmount(tester);
  });

  // Golden không tự kiểm màu; test này đảm bảo ảnh dùng đúng màu token.
  testWidgets(
    'màu token: nút warning, thanh bước primary, hộp info primarySoft',
    (tester) async {
      await open(tester);
      await fill(tester);

      final cta = tester.widget<FilledButton>(key('register-cta'));
      expect(
        cta.style!.backgroundColor!.resolve(<WidgetState>{}),
        AppColors.warning,
      );
      expect(AppColors.warning, const Color(0xFFB54708));

      final bar0 = tester.widget<Container>(key('step-bar-0'));
      expect((bar0.decoration! as BoxDecoration).color, AppColors.primary);
      final bar1 = tester.widget<Container>(key('step-bar-1'));
      expect((bar1.decoration! as BoxDecoration).color, AppColors.line);

      final info = tester.widget<Container>(key('info-box'));
      expect((info.decoration! as BoxDecoration).color, AppColors.primarySoft);
      await unmount(tester);
    },
  );
}
