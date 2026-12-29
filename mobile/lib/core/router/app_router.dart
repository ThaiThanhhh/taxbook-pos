import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/core/router/main_shell_screen.dart';
import 'package:dt13_pos/core/router/placeholder_scaffold.dart';
import 'package:dt13_pos/core/widgets/design_gallery_screen.dart';
import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';
import 'package:dt13_pos/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:dt13_pos/features/assistant/presentation/ocr_confirmation_screen.dart';
import 'package:dt13_pos/features/auth/presentation/forgot_pin/forgot_pin_page.dart';
import 'package:dt13_pos/features/auth/presentation/login/login_page.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_page.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_page.dart';
import 'package:dt13_pos/features/auth/presentation/phone_change/phone_change_page.dart';
import 'package:dt13_pos/features/auth/presentation/pin_gate/pin_gate_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/register/auth_register_page.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_info_page.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_page.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_pin_page.dart';
import 'package:dt13_pos/features/auth/presentation/settings/pin_change_page.dart';
import 'package:dt13_pos/features/auth/presentation/splash/splash_page.dart';
import 'package:dt13_pos/features/auth/presentation/welcome/welcome_page.dart';
import 'package:dt13_pos/features/home/presentation/home_dashboard_screen.dart';
import 'package:dt13_pos/features/home/presentation/notifications_screen.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_detail_screen.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_list_screen.dart';
import 'package:dt13_pos/features/ledger/presentation/bank_statements_screen.dart';
import 'package:dt13_pos/features/ledger/presentation/ledger_screen.dart';
import 'package:dt13_pos/features/ledger/presentation/manual_expense_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/business_info_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/business_setup_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/industry_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/setup_done_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/user_guide_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/welcome_screen.dart';
import 'package:dt13_pos/features/payment/presentation/payment_screen.dart';
import 'package:dt13_pos/features/reports/presentation/cashflow_screen.dart';
import 'package:dt13_pos/features/reports/presentation/daily_profit_screen.dart';
import 'package:dt13_pos/features/reports/presentation/reports_hub_screen.dart';
import 'package:dt13_pos/features/reports/presentation/top_products_screen.dart';
import 'package:dt13_pos/features/sales/presentation/morning_stock_screen.dart';
import 'package:dt13_pos/features/sales/presentation/product_form_page.dart';
import 'package:dt13_pos/features/sales/presentation/sales_history_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_order_detail_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_screen.dart';
import 'package:dt13_pos/features/settings/presentation/bank/bank_screen.dart';
import 'package:dt13_pos/features/settings/presentation/profile/profile_screen.dart';
import 'package:dt13_pos/features/settings/presentation/security/security_screen.dart';
import 'package:dt13_pos/features/settings/presentation/settings_screen.dart';
import 'package:dt13_pos/features/settings/presentation/support/support_screen.dart';
import 'package:dt13_pos/features/sync/presentation/sync_status_screen.dart';
import 'package:dt13_pos/features/tax/presentation/tax_return_draft_screen.dart';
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

/// Phát tín hiệu cho GoRouter chạy lại `redirect` mỗi khi trạng thái đăng
/// nhập đổi (mở phiên xong, đăng nhập, đăng xuất, hết phiên).
class AuthRefreshListenable extends ChangeNotifier {
  AuthRefreshListenable(Ref ref) {
    ref.listen(authControllerProvider, (_, _) => notifyListeners());
  }
}

/// Router luôn khởi động ở `/splash` (kể cả khi nền tảng gửi route mặc định
/// khác). Guard `authRedirect` lo việc đi đâu sau khi mở phiên xong:
/// `/login/phone`, `/onboarding` hoặc `/home`.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final refresh = AuthRefreshListenable(ref);
  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    overridePlatformDefaultLocation: true,
    debugLogDiagnostics: false,
    refreshListenable: refresh,
    redirect: (_, state) {
      final auth = ref.read(authControllerProvider);
      final path = state.uri.path;
      final redirect = authRedirect(auth, path);
      if (redirect != null) return redirect;
      if (AppRoutes.isOnboarding(path) &&
          path != AppRoutes.onboarding &&
          auth.value?.user?.isOwner == false &&
          !ref.read(fakeAuthActiveProvider)) {
        return AppRoutes.onboarding;
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', redirect: (_, _) => AppRoutes.splash),
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(path: AppRoutes.welcome, builder: (_, _) => const WelcomePage()),
      GoRoute(path: AppRoutes.authLogin, builder: (_, _) => const LoginPage()),
      GoRoute(
        path: AppRoutes.authRegister,
        builder: (_, _) => const AuthRegisterPage(),
      ),
      GoRoute(
        path: AppRoutes.registerInfo,
        // Chưa qua bước xác nhận mã (mở thẳng đường dẫn) → về form đăng ký.
        redirect: (_, _) => ref.read(registerPendingProvider) == null
            ? AppRoutes.authRegister
            : null,
        builder: (_, _) => const RegisterInfoPage(),
      ),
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
        path: AppRoutes.registerPin,
        // Chưa qua bước xác nhận mã (mở thẳng đường dẫn) → về form đăng ký.
        redirect: (_, _) => ref.read(registerPendingProvider) == null
            ? AppRoutes.register
            : null,
        builder: (_, _) => const RegisterPinPage(),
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
        path: AppRoutes.pinGate,
        // Không có phiên → không có gì để bảo vệ, về đăng nhập. Có phiên mà
        // đã xác nhận PIN rồi → guard chung tự đưa vào app.
        redirect: (_, _) {
          final auth = ref.read(authControllerProvider).value;
          if (auth == null || !auth.isSignedIn) return AppRoutes.login;
          return null;
        },
        builder: (_, state) {
          final phone =
              ref.read(authControllerProvider).value?.user?.phone ??
              (state.extra is String ? state.extra as String : '');
          return PinGatePage(phone: phone);
        },
      ),
      GoRoute(
        path: AppRoutes.phoneChange,
        builder: (_, _) => const PhoneChangePage(),
      ),
      GoRoute(
        path: AppRoutes.pinChange,
        builder: (_, _) => const PinChangePage(),
      ),
      GoRoute(
        path: AppRoutes.settingsProfile,
        builder: (_, _) => const ProfileScreen(),
      ),
      GoRoute(
        path: AppRoutes.settingsBank,
        builder: (_, _) => const BankScreen(),
      ),
      GoRoute(
        path: AppRoutes.settingsSecurity,
        builder: (_, _) => const SecurityScreen(),
      ),
      GoRoute(
        path: AppRoutes.settingsSupport,
        builder: (_, _) => const SupportScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const WelcomeScreen(),
      ),
      // Sửa khai báo hộ sau khi đã thiết lập: không nằm trong /onboarding*
      // nên auth_redirect không đẩy tài khoản đã setup về Trang chủ.
      // Chỉ chủ hộ (isOwner) mới được vào; nhân viên bị redirect về /home.
      GoRoute(
        path: AppRoutes.businessSetup,
        redirect: (context, state) {
          final authState = ref.read(authControllerProvider);
          final isOwner = authState.value?.user?.isOwner ?? true;
          return isOwner ? null : AppRoutes.home;
        },
        builder: (_, _) => const BusinessSetupScreen(),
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
      // Khung 4 tab đáy. Thứ tự branch phải trùng
      // `MainShellScreen.destinations`:
      //   0 Trang chủ · 1 Báo cáo · 2 Sổ thu chi · 3 Thêm
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => MainShellScreen(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (_, _) =>
                    const HomeDashboardScreen(showBottomNav: false),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.reports,
                builder: (_, _) => const ReportsHubScreen(showBottomNav: false),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.ledger,
                builder: (_, _) => const LedgerScreen(showBottomNav: false),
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
      GoRoute(
        path: AppRoutes.notifications,
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(
        path: AppRoutes.guide,
        builder: (_, _) => const UserGuideScreen(),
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
        path: AppRoutes.cashflow,
        builder: (_, _) => const CashflowScreen(),
      ),
      GoRoute(
        path: AppRoutes.bankStatements,
        builder: (_, _) => const BankStatementsScreen(),
      ),
      GoRoute(
        path: AppRoutes.manualExpense,
        builder: (_, _) => const ManualExpenseScreen(),
      ),
      // Thuế: mở toàn màn (không có thanh tab), dùng khi cần xem/tính thuế.
      GoRoute(
        path: AppRoutes.tax,
        builder: (_, _) => const TaxScreen(showBottomNav: false),
      ),
      GoRoute(
        path: AppRoutes.taxReturnDraft,
        builder: (_, _) => const TaxReturnDraftScreen(),
      ),
      // Toàn màn, không có thanh tab.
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
        path: AppRoutes.syncStatus,
        builder: (_, _) => const SyncStatusScreen(),
      ),
      GoRoute(
        path: AppRoutes.invoices,
        builder: (_, _) => const InvoiceListScreen(),
      ),
      GoRoute(
        path: AppRoutes.invoiceDetail,
        builder: (_, state) {
          final id = state.pathParameters['id']!;
          return InvoiceDetailScreen(key: ValueKey(id), invoiceId: id);
        },
      ),
      GoRoute(
        path: AppRoutes.productNew,
        builder: (_, _) => const ProductFormPage(),
      ),
      GoRoute(
        path: AppRoutes.morningStock,
        builder: (_, _) => const MorningStockScreen(),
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
      // /pos mở toàn màn từ Trang chủ; không còn nằm trong thanh tab.
      GoRoute(path: AppRoutes.sales, builder: (_, _) => const SalesScreen()),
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
