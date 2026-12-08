import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/main_shell_screen.dart';
import 'package:dt13_pos/core/widgets/design_gallery_screen.dart';
import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';
import 'package:dt13_pos/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:dt13_pos/features/assistant/presentation/ocr_confirmation_screen.dart';
import 'package:dt13_pos/features/auth/presentation/login_screen.dart';
import 'package:dt13_pos/features/auth/presentation/splash_screen.dart';
import 'package:dt13_pos/features/ledger/presentation/ledger_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/business_setup_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/user_guide_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/welcome_tour_screen.dart';
import 'package:dt13_pos/features/payment/presentation/payment_screen.dart';
import 'package:dt13_pos/features/reports/presentation/daily_profit_screen.dart';
import 'package:dt13_pos/features/reports/presentation/reports_hub_screen.dart';
import 'package:dt13_pos/features/reports/presentation/top_products_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_history_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_screen.dart';
import 'package:dt13_pos/features/settings/presentation/settings_screen.dart';
import 'package:dt13_pos/features/tax/presentation/tax_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_router.g.dart';

/// Tham số truyền sang [OcrConfirmationScreen] qua `GoRouterState.extra`.
class OcrConfirmationArgs {
  const OcrConfirmationArgs({
    required this.initialData,
    this.filePath,
    this.imageBytes,
  });

  final OcrInvoiceResult initialData;
  final String? filePath;
  final Uint8List? imageBytes;
}

/// Router luôn khởi động ở `/splash` để Splash đọc token xong mới chọn
/// `/sales` hoặc `/login`.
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
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            MainShellScreen(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.sales,
                builder: (_, _) => const SalesScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.ledger,
                builder: (_, _) => const LedgerScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.reports,
                builder: (_, _) => const ReportsHubScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.tax,
                builder: (_, _) => const TaxScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (_, _) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(path: AppRoutes.sales, builder: (_, _) => const SalesScreen()),
      GoRoute(path: AppRoutes.ledger, builder: (_, _) => const LedgerScreen()),
      GoRoute(
        path: AppRoutes.reports,
        builder: (_, _) => const ReportsHubScreen(),
      ),
      GoRoute(path: AppRoutes.tax, builder: (_, _) => const TaxScreen()),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.guide,
        builder: (_, _) => const UserGuideScreen(),
      ),
      GoRoute(
        path: AppRoutes.assistant,
        builder: (_, state) => AssistantChatScreen(
          initialQuestion: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: AppRoutes.ocrConfirmation,
        builder: (_, state) {
          final extra = state.extra;
          if (extra is OcrConfirmationArgs) {
            return OcrConfirmationScreen(
              initialData: extra.initialData,
              filePath: extra.filePath,
              imageBytes: extra.imageBytes,
            );
          }
          return const Scaffold(
            body: Center(
              child: Text('Vui lòng chọn ảnh hóa đơn trước khi đối soát.'),
            ),
          );
        },
      ),
      GoRoute(
        path: AppRoutes.dailyProfit,
        builder: (_, _) => const DailyProfitScreen(),
      ),
      GoRoute(
        path: AppRoutes.topProducts,
        builder: (_, _) => const TopProductsScreen(),
      ),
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
