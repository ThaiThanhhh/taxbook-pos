import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/widgets/design_gallery_screen.dart';
import 'package:dt13_pos/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:dt13_pos/features/auth/presentation/login_screen.dart';
import 'package:dt13_pos/features/auth/presentation/splash_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/business_setup_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/user_guide_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/welcome_tour_screen.dart';
import 'package:dt13_pos/features/payment/presentation/payment_screen.dart';
import 'package:dt13_pos/features/reports/presentation/daily_profit_screen.dart';
import 'package:dt13_pos/features/reports/presentation/top_products_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_history_screen.dart';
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
        path: AppRoutes.welcome,
        builder: (_, _) => const WelcomeTourScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const BusinessSetupScreen(),
      ),
      GoRoute(
        path: AppRoutes.guide,
        builder: (_, _) => const UserGuideScreen(),
      ),
      GoRoute(
        path: AppRoutes.assistant,
        builder: (_, _) => const AssistantChatScreen(),
      ),
      GoRoute(
        path: AppRoutes.dailyProfit,
        builder: (_, _) => const DailyProfitScreen(),
      ),
      GoRoute(
        path: AppRoutes.topProducts,
        builder: (_, _) => const TopProductsScreen(),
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
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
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
