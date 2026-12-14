import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/core/router/placeholder_scaffold.dart';
import 'package:dt13_pos/core/widgets/design_gallery_screen.dart';
import 'package:dt13_pos/features/auth/presentation/forgot_pin/forgot_pin_page.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_page.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_page.dart';
import 'package:dt13_pos/features/auth/presentation/phone_change/phone_change_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_page.dart';
import 'package:dt13_pos/features/auth/presentation/splash/splash_page.dart';
import 'package:dt13_pos/features/onboarding/presentation/business_info_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/industry_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/setup_done_screen.dart';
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

/// Phát tín hiệu cho GoRouter chạy lại `redirect` mỗi khi trạng thái đăng
/// nhập đổi (mở phiên xong, đăng nhập, đăng xuất, hết phiên).
class AuthRefreshListenable extends ChangeNotifier {
  AuthRefreshListenable(Ref ref) {
    ref.listen(authControllerProvider, (_, _) => notifyListeners());
  }
}

/// Router luôn khởi động ở `/splash` (kể cả khi nền tảng gửi route mặc định
/// khác). Guard `authRedirect` lo việc đi đâu sau khi mở phiên xong:
/// `/login/phone`, `/onboarding` hoặc `/pos`.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final refresh = AuthRefreshListenable(ref);
  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    overridePlatformDefaultLocation: true,
    debugLogDiagnostics: false,
    refreshListenable: refresh,
    redirect: (_, state) =>
        authRedirect(ref.read(authControllerProvider), state.uri.path),
    routes: [
      GoRoute(path: '/', redirect: (_, _) => AppRoutes.splash),
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const PhonePage()),
      GoRoute(
        path: AppRoutes.loginOtp,
        // Chưa xin mã (mở thẳng đường dẫn) → về nhập số, không dựng OtpPage.
        redirect: (_, _) =>
            ref.read(loginChallengeProvider) == null ? AppRoutes.login : null,
        builder: (_, _) => const OtpPage(),
      ),
      GoRoute(
        path: AppRoutes.register,
        // `extra` = số đã gõ ở M-10a (điền sẵn); không có thì để trống.
        builder: (_, state) => RegisterPage(
          prefillPhone: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: AppRoutes.support,
        builder: (_, _) => const PlaceholderScaffold(title: 'Hỗ trợ'),
      ),
      GoRoute(
        path: AppRoutes.pinForgot,
        // `extra` = số đăng nhập (đã gõ ở M-10a). Không có số thì không có
        // gì để đặt lại → về nhập số.
        redirect: (_, state) => state.extra is String ? null : AppRoutes.login,
        builder: (_, state) => ForgotPinPage(phone: state.extra! as String),
      ),
      GoRoute(
        path: AppRoutes.phoneChange,
        builder: (_, _) => const PhoneChangePage(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const WelcomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboardingInfo,
        builder: (_, _) => const BusinessInfoScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboardingIndustry,
        builder: (_, state) =>
            IndustryScreen(continueToDone: state.extra == true),
      ),
      GoRoute(
        path: AppRoutes.onboardingDone,
        builder: (_, _) => const SetupDoneScreen(),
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
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
}
