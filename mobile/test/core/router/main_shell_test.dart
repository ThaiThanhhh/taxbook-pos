import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/feature_stub_screen.dart';
import 'package:dt13_pos/core/router/main_shell_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Khung 4 tab + các route dẫn tới màn của nhóm khác. Dùng router rút gọn
/// (không guard/đăng nhập) để chỉ kiểm cấu trúc tab và điều hướng.
GoRouter _router() => GoRouter(
  initialLocation: AppRoutes.home,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => MainShellScreen(navigationShell: shell),
      branches: [
        for (final path in [
          AppRoutes.home,
          AppRoutes.reports,
          AppRoutes.ledger,
          AppRoutes.settings,
        ])
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: path,
                builder: (_, _) => FeatureStubScreen(title: 'màn $path'),
              ),
            ],
          ),
      ],
    ),
    GoRoute(
      path: AppRoutes.sales,
      builder: (_, _) => const FeatureStubScreen(title: 'màn sales'),
    ),
    GoRoute(
      path: AppRoutes.tax,
      builder: (_, _) => const FeatureStubScreen(title: 'màn tax'),
    ),
    GoRoute(
      path: AppRoutes.assistant,
      builder: (_, _) => const FeatureStubScreen(title: 'màn assistant'),
    ),
    GoRoute(
      path: AppRoutes.ocrConfirmation,
      builder: (_, _) => const FeatureStubScreen(title: 'màn ocr'),
    ),
  ],
);

Future<GoRouter> _pump(WidgetTester t) async {
  final router = _router();
  addTearDown(router.dispose);
  await t.pumpWidget(MaterialApp.router(routerConfig: router));
  await t.pumpAndSettle();
  return router;
}

void main() {
  group('AppRoutes · tuyến mới', () {
    test('đúng đường dẫn', () {
      expect(AppRoutes.home, '/home');
      expect(AppRoutes.ledger, '/ledger');
      expect(AppRoutes.reports, '/reports');
      expect(AppRoutes.tax, '/tax');
      expect(AppRoutes.assistant, '/assistant');
      expect(AppRoutes.ocrConfirmation, '/ocr-confirmation');
    });

    test('nằm trong AppRoutes.all và không công khai', () {
      for (final p in [
        AppRoutes.home,
        AppRoutes.ledger,
        AppRoutes.reports,
        AppRoutes.tax,
        AppRoutes.assistant,
        AppRoutes.ocrConfirmation,
      ]) {
        expect(AppRoutes.all, contains(p));
        expect(AppRoutes.isPublic(p), isFalse, reason: p);
      }
    });
  });

  group('MainShellScreen', () {
    test('có đúng 4 tab theo thứ tự', () {
      expect(MainShellScreen.destinations.map((d) => d.label).toList(), [
        'Trang chủ',
        'Báo cáo',
        'Sổ thu chi',
        'Thêm',
      ]);
    });

    testWidgets('hiện thanh 4 tab, mở ở tab Trang chủ', (t) async {
      await _pump(t);
      expect(find.byKey(MainShellScreen.barKey), findsOneWidget);
      expect(find.byType(NavigationDestination), findsNWidgets(4));
      expect(
        t
            .widget<NavigationBar>(find.byKey(MainShellScreen.barKey))
            .selectedIndex,
        0,
      );
    });

    for (final c in [
      (label: 'Báo cáo', path: AppRoutes.reports, index: 1),
      (label: 'Sổ thu chi', path: AppRoutes.ledger, index: 2),
      (label: 'Thêm', path: AppRoutes.settings, index: 3),
    ]) {
      testWidgets('bấm tab "${c.label}" → ${c.path}', (t) async {
        final router = await _pump(t);
        await t.tap(
          find.descendant(
            of: find.byKey(MainShellScreen.barKey),
            matching: find.text(c.label),
          ),
        );
        await t.pumpAndSettle();
        expect(router.state.uri.path, c.path);
        expect(
          t
              .widget<NavigationBar>(find.byKey(MainShellScreen.barKey))
              .selectedIndex,
          c.index,
        );
      });
    }

    testWidgets('/pos là toàn màn, không có thanh tab', (t) async {
      final router = await _pump(t);
      router.go(AppRoutes.sales);
      await t.pumpAndSettle();
      expect(find.text('màn sales'), findsOneWidget);
      expect(find.byKey(MainShellScreen.barKey), findsNothing);
    });

    testWidgets('chuyển tab rồi quay lại Trang chủ', (t) async {
      final router = await _pump(t);
      Future<void> tapTab(String label) async {
        await t.tap(
          find.descendant(
            of: find.byKey(MainShellScreen.barKey),
            matching: find.text(label),
          ),
        );
        await t.pumpAndSettle();
      }

      await tapTab('Báo cáo');
      await tapTab('Trang chủ');
      expect(router.state.uri.path, AppRoutes.home);
    });

    testWidgets(
      'bấm nút Back hệ thống ở tab Báo cáo / Sổ thu chi / Thêm sẽ quay về Trang chủ',
      (t) async {
        final router = await _pump(t);
        for (final label in ['Báo cáo', 'Sổ thu chi', 'Thêm']) {
          await t.tap(
            find.descendant(
              of: find.byKey(MainShellScreen.barKey),
              matching: find.text(label),
            ),
          );
          await t.pumpAndSettle();
          expect(router.state.uri.path, isNot(AppRoutes.home));

          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(router.state.uri.path, AppRoutes.home);
        }
      },
    );

    testWidgets('/pos là toàn màn, không có thanh tab', (t) async {
      final router = await _pump(t);
      router.go(AppRoutes.sales);
      await t.pumpAndSettle();
      expect(find.text('màn sales'), findsOneWidget);
      expect(find.byKey(MainShellScreen.barKey), findsNothing);
    });

    testWidgets(
      '/assistant và /ocr-confirmation là toàn màn, không có thanh tab',
      (t) async {
        final router = await _pump(t);
        router.go(AppRoutes.assistant);
        await t.pumpAndSettle();
        expect(find.text('màn assistant'), findsOneWidget);
        expect(find.byKey(MainShellScreen.barKey), findsNothing);

        router.go(AppRoutes.ocrConfirmation);
        await t.pumpAndSettle();
        expect(find.text('màn ocr'), findsOneWidget);
        expect(find.byKey(MainShellScreen.barKey), findsNothing);
      },
    );

    testWidgets('/tax là toàn màn, không có thanh tab', (t) async {
      final router = await _pump(t);
      router.go(AppRoutes.tax);
      await t.pumpAndSettle();
      expect(find.text('màn tax'), findsOneWidget);
      expect(find.byKey(MainShellScreen.barKey), findsNothing);
    });
  });
}
