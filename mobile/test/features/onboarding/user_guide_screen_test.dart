import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/onboarding/presentation/user_guide_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _pumpGuide(WidgetTester tester) async {
  final router = GoRouter(
    initialLocation: AppRoutes.guide,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const Scaffold(body: Text('HOME_STUB')),
      ),
      GoRoute(
        path: AppRoutes.guide,
        builder: (_, _) => const UserGuideScreen(),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  );
}

void main() {
  testWidgets('Hiển thị đủ bốn bước hướng dẫn', (tester) async {
    await _pumpGuide(tester);

    expect(find.text('Thiết lập Hộ kinh doanh'), findsOneWidget);
    expect(find.text('Bán hàng & Ghi nhận doanh thu'), findsOneWidget);
    expect(find.text('Chụp hóa đơn chi phí bằng AI (OCR)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Xem báo cáo & Tự tính thuế 2026'),
      300,
    );
    expect(find.text('Xem báo cáo & Tự tính thuế 2026'), findsOneWidget);
  });

  testWidgets('Mở rộng được câu hỏi thường gặp', (tester) async {
    await _pumpGuide(tester);

    const question = 'Mất kết nối Internet có bán hàng được không?';
    await tester.scrollUntilVisible(find.text(question), 300);
    await tester.ensureVisible(find.text(question));
    await tester.pumpAndSettle();
    await tester.tap(find.text(question));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        'Ứng dụng lưu đơn hàng ngay trên thiết bị khi ngoại tuyến',
      ),
      findsOneWidget,
    );
  });
}
