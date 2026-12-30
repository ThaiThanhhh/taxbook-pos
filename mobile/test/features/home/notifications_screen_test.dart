import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/home/data/reminders_repository.dart';
import 'package:dt13_pos/features/home/domain/reminder_model.dart';
import 'package:dt13_pos/features/home/presentation/notifications_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          remindersRepositoryProvider.overrideWithValue(
            _FakeRemindersRepository(isOfflineFallback: true),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tin chưa đọc'), findsOneWidget);
    expect(find.text('Bạn không có tin chưa đọc'), findsOneWidget);
    expect(find.byIcon(Icons.mark_email_read_outlined), findsOneWidget);
    expect(
      find.text('Ngoại tuyến: danh sách nhắc hạn tạm thời chưa thể đồng bộ.'),
      findsOneWidget,
    );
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

    await tester.tap(find.text('Đã đọc'));
    await tester.pumpAndSettle();

    expect(find.text('Đã đọc'), findsOneWidget);
    expect(find.text('Chưa có thông báo nào'), findsOneWidget);
    expect(find.byIcon(Icons.mark_email_read_outlined), findsNothing);

    await tester.tap(find.text('Tin chưa đọc'));
    await tester.pumpAndSettle();

    expect(find.text('Tin chưa đọc'), findsOneWidget);
    expect(find.text('Bạn không có tin chưa đọc'), findsOneWidget);
    expect(find.text('Chưa có thông báo nào'), findsNothing);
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

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          remindersRepositoryProvider.overrideWithValue(
            _FakeRemindersRepository(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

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

  testWidgets('Hiển thị nhắc hạn và mở màn thuế khi chạm', (tester) async {
    final router = GoRouter(
      initialLocation: AppRoutes.notifications,
      routes: [
        GoRoute(
          path: AppRoutes.notifications,
          builder: (_, _) => const NotificationsScreen(),
        ),
        GoRoute(
          path: AppRoutes.tax,
          builder: (_, _) => const Scaffold(body: Text('Màn hình thuế test')),
        ),
        GoRoute(
          path: AppRoutes.ledger,
          builder: (_, _) => const Scaffold(body: Text('Màn hình sổ thu test')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          remindersRepositoryProvider.overrideWithValue(
            _FakeRemindersRepository(
              items: const [
                ReminderItem(
                  id: 'tax-1',
                  type: 'TAX_FILING',
                  title: 'Nộp tờ khai quý',
                  message: 'Hạn nộp sắp tới',
                  dueDate: '2026-12-31',
                  isRead: false,
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Nhắc hạn chưa đọc hiển thị ngay khi mở màn Thông báo (không cần bấm chuyển tab).
    expect(find.text('Nộp tờ khai quý'), findsOneWidget);
    await tester.tap(find.text('Nộp tờ khai quý'));
    await tester.pumpAndSettle();

    expect(find.text('Màn hình thuế test'), findsOneWidget);
  });
}

class _FakeRemindersRepository implements RemindersRepository {
  _FakeRemindersRepository({
    this.items = const [],
    this.isOfflineFallback = false,
  });

  final List<ReminderItem> items;
  final bool isOfflineFallback;

  @override
  Future<ReminderListResult> listReminders() async {
    return ReminderListResult(
      items: items,
      isOfflineFallback: isOfflineFallback,
    );
  }
}
