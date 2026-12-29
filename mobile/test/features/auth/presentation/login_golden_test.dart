@Tags(['golden'])
library;

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/login_harness.dart';

/// Golden so khớp màu token (bg, primary, primarySoft, warning, line...).
/// Cập nhật: flutter test --update-goldens test/features/auth/presentation/login_golden_test.dart
void main() {
  setUpAll(loadAuthGoldenFonts);

  testWidgets('golden M-10a: nhập SĐT hợp lệ, phím → bật', (tester) async {
    final h = LoginHarness();
    await pumpLoginApp(tester, h);
    await tapKeys(tester, '0901234567');

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10a_phone_valid.png'),
    );
    await unmount(tester);
  });

  testWidgets('golden M-10a: mất mạng + sai đầu số', (tester) async {
    final h = LoginHarness(online: false);
    await pumpLoginApp(tester, h);
    await tapKeys(tester, '29');
    await tester.pump();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10a_offline_error.png'),
    );
    await unmount(tester);
  });

  testWidgets('golden M-10b: ô OTP rỗng · đang nhập · đã điền', (tester) async {
    tester.view.physicalSize = const Size(390, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const Scaffold(
          backgroundColor: Color(0xFFF7F9F8),
          body: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              OtpBoxes(code: '', blinkCursor: false),
              OtpBoxes(code: '123', blinkCursor: false),
              OtpBoxes(code: '123456', blinkCursor: false),
            ],
          ),
        ),
      ),
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10b_otp_boxes_states.png'),
    );
  });

  testWidgets('golden M-10b: màn nhập mã, đã gõ 3 số', (tester) async {
    final h = LoginHarness()..seedChallenge();
    await pumpLoginApp(tester, h, location: AppRoutes.loginOtp);
    await tester.pump();
    await tapKeys(tester, '123');

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/m10b_page_typing.png'),
    );
    await unmount(tester);
  });
}
