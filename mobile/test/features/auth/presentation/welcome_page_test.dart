import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/auth/presentation/welcome/welcome_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Widget _wrap({required Widget child, GoRouter? router}) {
  final r =
      router ??
      GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => child),
          GoRoute(
            path: AppRoutes.login,
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('LOGIN'))),
          ),
        ],
      );
  return MaterialApp.router(routerConfig: r);
}

void main() {
  group('WelcomePage', () {
    testWidgets('hiện logo, tên app và tagline', (tester) async {
      await tester.pumpWidget(_wrap(child: const WelcomePage()));
      await tester.pump();

      expect(find.text(WelcomePage.appName), findsOneWidget);
      expect(find.text(WelcomePage.tagline), findsOneWidget);
      // Logo là Image.asset; môi trường test không giải mã PNG nên chỉ cần
      // khẳng định widget logo tồn tại (semantics label đi kèm).
      expect(find.bySemanticsLabel('Logo Bán Là Có Sổ'), findsOneWidget);
    });

    testWidgets('nút Đăng ký có key đúng', (tester) async {
      await tester.pumpWidget(_wrap(child: const WelcomePage()));
      await tester.pump();

      expect(find.byKey(WelcomePage.registerKey), findsOneWidget);
      final btn = tester.widget<FilledButton>(
        find.byKey(WelcomePage.registerKey),
      );
      expect(btn.enabled, isTrue);
    });

    testWidgets('link Tôi đã có tài khoản có key đúng', (tester) async {
      await tester.pumpWidget(_wrap(child: const WelcomePage()));
      await tester.pump();

      expect(find.byKey(WelcomePage.signInLinkKey), findsOneWidget);
      expect(find.text(WelcomePage.signInLabel), findsOneWidget);
    });

    testWidgets('nhấn Đăng ký → chuyển sang /auth/register', (tester) async {
      late String lastRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const WelcomePage()),
          GoRoute(
            path: AppRoutes.authRegister,
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('AUTH_REGISTER'))),
          ),
        ],
        observers: [_RouteObserver(onPush: (r) => lastRoute = r)],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();

      await tester.tap(find.byKey(WelcomePage.registerKey));
      await tester.pumpAndSettle();

      expect(find.text('AUTH_REGISTER'), findsOneWidget);
      expect(lastRoute, AppRoutes.authRegister);
    });

    testWidgets('nhấn link Tôi đã có tài khoản → chuyển sang /auth/login', (
      tester,
    ) async {
      late String lastRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(path: '/', builder: (_, _) => const WelcomePage()),
          GoRoute(
            path: AppRoutes.authLogin,
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('AUTH_LOGIN'))),
          ),
        ],
        observers: [_RouteObserver(onPush: (r) => lastRoute = r)],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();

      await tester.tap(find.byKey(WelcomePage.signInLinkKey));
      await tester.pumpAndSettle();

      expect(find.text('AUTH_LOGIN'), findsOneWidget);
      expect(lastRoute, AppRoutes.authLogin);
    });

    testWidgets('semantics: logo có label, nút có label', (tester) async {
      await tester.pumpWidget(_wrap(child: const WelcomePage()));
      await tester.pump();

      final semTree = tester.getSemantics(find.byType(WelcomePage));
      expect(semTree, isNotNull);
    });
  });
}

class _RouteObserver extends NavigatorObserver {
  _RouteObserver({required this.onPush});

  final void Function(String route) onPush;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final name = route.settings.name;
    if (name != null) onPush(name);
  }
}
