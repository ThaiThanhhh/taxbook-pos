import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/main_shell_screen.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/features/onboarding/presentation/user_guide_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// Reproduce: từ /guide (ngoài shell) bấm "Trang chủ" trên AppBottomNavBar.
GoRouter _router() => GoRouter(
  initialLocation: AppRoutes.home,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => MainShellScreen(navigationShell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (_, _) =>
                  const Scaffold(body: Center(child: Text('HOME'))),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.settings,
              builder: (_, _) =>
                  const Scaffold(body: Center(child: Text('SETTINGS'))),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.ledger,
              builder: (_, _) =>
                  const Scaffold(body: Center(child: Text('LEDGER'))),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.reports,
              builder: (_, _) =>
                  const Scaffold(body: Center(child: Text('REPORTS'))),
            ),
          ],
        ),
      ],
    ),
    GoRoute(path: AppRoutes.guide, builder: (_, _) => const UserGuideScreen()),
  ],
);

Future<GoRouter> _pump(WidgetTester t) async {
  final router = _router();
  addTearDown(router.dispose);
  await t.pumpWidget(
    MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
  );
  await t.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('từ /guide bấm Trang chủ → về /home', (t) async {
    final router = await _pump(t);
    unawaited(router.push(AppRoutes.guide));
    await t.pumpAndSettle();
    expect(find.byType(UserGuideScreen), findsOneWidget);

    // Bấm "Trang chủ" trên AppBottomNavBar của UserGuideScreen.
    await t.tap(
      find.descendant(
        of: find.byType(AppBottomNavBar),
        matching: find.text('Trang chủ'),
      ),
    );
    await t.pumpAndSettle();

    expect(router.state.uri.path, AppRoutes.home);
    expect(find.text('HOME'), findsOneWidget);
  });
}
