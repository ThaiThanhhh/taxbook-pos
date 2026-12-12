import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/widgets/design_gallery_screen.dart';
import 'package:dt13_pos/features/auth/presentation/login_screen.dart';
import 'package:dt13_pos/features/auth/presentation/splash_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/welcome_screen.dart';
import 'package:dt13_pos/features/payment/presentation/payment_screen.dart';
import 'package:dt13_pos/features/sales/presentation/product_form_page.dart';
import 'package:dt13_pos/features/sales/presentation/sales_history_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_order_detail_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_screen.dart';
import 'package:dt13_pos/features/settings/presentation/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_router.g.dart';

/// Router luôn khởi động ở `/splash` (kể cả khi nền tảng gửi route mặc định
/// khác) để Splash đọc token xong mới chọn `/sales` hoặc `/login`.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    overridePlatformDefaultLocation: true,
    debugLogDiagnostics: false,
    routes: [
      GoRoute(path: '/', redirect: (_, _) => AppRoutes.splash),
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginScreen()),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const WelcomeScreen(),
      ),
      GoRoute(path: AppRoutes.sales, builder: (_, _) => const SalesScreen()),
      GoRoute(
        path: AppRoutes.payment,
        builder: (_, state) => PaymentScreen(
          request: state.extra is CheckoutRequest
              ? state.extra as CheckoutRequest
              : null,
        ),
      ),
      GoRoute(
        path: AppRoutes.history,
        builder: (_, _) => const SalesHistoryScreen(),
      ),
      GoRoute(
        path: AppRoutes.historyDetail,
        builder: (_, state) {
          final id = state.pathParameters['id']!;
          return SalesOrderDetailScreen(key: ValueKey(id), orderId: id);
        },
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.productNew,
        builder: (_, _) => const ProductFormPage(),
      ),
      GoRoute(
        path: AppRoutes.productEdit,
        builder: (_, state) {
          final id = state.pathParameters['id']!;
          return ProductFormPage(key: ValueKey(id), productId: id);
        },
      ),
      if (kDebugMode)
        GoRoute(
          path: AppRoutes.designGallery,
          builder: (_, _) => const DesignGalleryScreen(),
        ),
    ],
    errorBuilder: (_, state) => Scaffold(
      body: Center(child: Text('Không tìm thấy trang: ${state.uri}')),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
}
