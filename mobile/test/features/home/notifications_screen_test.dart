import 'package:dt13_pos/features/home/presentation/notifications_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('Thông báo chuyển nội dung giữa Đã đọc và Tin chưa đọc', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const NotificationsScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    expect(find.text('Đã đọc'), findsOneWidget);
    expect(find.text('Chưa có thông báo nào'), findsOneWidget);
    final readTab = find
        .ancestor(of: find.text('Đã đọc'), matching: find.byType(Expanded))
        .first;
    final unreadTab = find
        .ancestor(
          of: find.text('Tin chưa đọc'),
          matching: find.byType(Expanded),
        )
        .first;
    expect(
      tester.getSize(readTab).width,
      closeTo(tester.getSize(unreadTab).width, 0.1),
    );

    await tester.tap(find.text('Tin chưa đọc'));
    await tester.pumpAndSettle();

    expect(find.text('Tin chưa đọc'), findsOneWidget);
    expect(find.text('Bạn không có tin chưa đọc'), findsOneWidget);
    expect(find.byIcon(Icons.mark_email_read_outlined), findsOneWidget);
    expect(find.text('Chưa có thông báo nào'), findsNothing);

    await tester.tap(find.text('Đã đọc'));
    await tester.pumpAndSettle();

    expect(find.text('Đã đọc'), findsOneWidget);
    expect(find.text('Chưa có thông báo nào'), findsOneWidget);
    expect(find.byIcon(Icons.mark_email_read_outlined), findsNothing);
  });

  testWidgets('Nút chuông đổi biểu tượng và thông báo khi bật tắt', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (_, _) => const NotificationsScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
    await tester.tap(find.byIcon(Icons.notifications_outlined));
    await tester.pump();

    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    expect(find.text('Bạn đã tắt thông báo'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.notifications_off_outlined));
    await tester.pump();

    expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);
    expect(find.text('Bạn đã mở thông báo'), findsOneWidget);
  });
}
