/// Đường dẫn route dùng chung. Luôn dùng hằng số này, không hard-code chuỗi.
abstract final class AppRoutes {
  static const String splash = '/splash';

  /// Màn chào mừng — điểm vào khi chưa đăng nhập. Route công khai.
  static const String welcome = '/welcome';

  /// Màn đăng nhập mới: SĐT + PIN (1 lần). Route công khai.
  static const String authLogin = '/auth/login';

  /// Màn đăng ký mới: SĐT + PIN (2 lần). Route công khai.
  static const String authRegister = '/auth/register';

  /// Bước cuối đăng ký: nhập thông tin hộ KD. Route công khai.
  static const String registerInfo = '/register/info';

  /// M-01 · Nhập số điện thoại (luồng cũ). Route công khai.
  static const String login = '/login/phone';

  /// Nhập mã xác nhận. Route công khai (màn hình làm ở PR sau).
  static const String loginOtp = '/login/otp';
  static const String register = '/register';
  static const String registerPin = '/register/pin';
  static const String pinForgot = '/pin/forgot';

  /// Màn PIN hằng ngày (mở app đã có phiên): kiểm PIN trên máy.
  static const String pinGate = '/pin/gate';

  /// M-10f · Đổi số điện thoại. Cần đăng nhập (mở từ Tùy chỉnh).
  static const String phoneChange = '/settings/phone';

  /// M-04 · Tùy chỉnh → Đổi mã PIN.
  static const String pinChange = '/settings/pin';

  /// Tùy chỉnh → Thông tin cá nhân.
  static const String settingsProfile = '/settings/profile';

  /// Tùy chỉnh → Thông tin ngân hàng.
  static const String settingsBank = '/settings/bank';

  /// Tùy chỉnh → Bảo mật (đổi SĐT / đổi PIN).
  static const String settingsSecurity = '/settings/security';

  /// Tùy chỉnh → Tiện ích và hỗ trợ.
  static const String settingsSupport = '/settings/support';

  /// M-94 · Giới thiệu / Hỗ trợ. Công khai để người chưa đăng nhập xin giúp đỡ.
  static const String support = '/support';

  /// M-30 · Bán hàng. Tab 2 của khung 5 tab; tên 'sales' giữ cho code cũ,
  /// đường dẫn /pos.
  static const String sales = '/pos';

  /// Trang chủ. Tab 1 của khung 5 tab; tổng quan doanh thu và thông báo.
  static const String home = '/home';

  /// Nhắc hạn & Thông báo (M-74).
  static const String notifications = '/notifications';

  static const String payment = '/payment';
  static const String history = '/history';
  static const String historyDetail = '$history/:id';

  static String historyDetailLocation(String id) =>
      '$history/${Uri.encodeComponent(id)}';

  /// M-91 · Trạng thái đồng bộ / hàng đợi chờ gửi (F18).
  static const String syncStatus = '/sync-status';

  /// M-40 · Danh sách hóa đơn điện tử (F21).
  static const String invoices = '/invoices';
  static const String invoiceDetail = '$invoices/:id';

  static String invoiceDetailLocation(String id) =>
      '$invoices/${Uri.encodeComponent(id)}';

  static const String settings = '/settings';
  static const String guide = '/guide';

  /// Sổ thu chi. Tab 4 của khung 5 tab; màn do nhánh ledger làm.
  static const String ledger = '/ledger';

  /// Nhập sao kê & đối soát CSV (M-54).
  static const String bankStatements = '/ledger/bank-statements';

  /// Nhập chi phí tay (M-52).
  static const String manualExpense = '/ledger/expenses/new';

  /// Báo cáo. Tab 3 của khung 5 tab; màn do nhánh reports làm.
  static const String reports = '/reports';
  static const String dailyProfit = '/reports/daily-profit';
  static const String topProducts = '/reports/top-products';
  static const String cashflow = '/reports/cashflow';

  /// Thuế. Mở toàn màn từ Tùy chỉnh hoặc báo cáo; không nằm trong thanh tab.
  static const String tax = '/tax';

  /// Tờ khai nháp & Chốt kỳ thuế (M-72).
  static const String taxReturnDraft = '/tax/return-draft';

  /// Trợ lý AI. Mở toàn màn từ các tab, không nằm trong thanh tab.
  static const String assistant = '/assistant';

  /// Đối soát hóa đơn OCR. Nhận dữ liệu qua `GoRouterState.extra`.
  static const String ocrConfirmation = '/ocr-confirmation';

  /// Form thêm sản phẩm (M-21). Tách khỏi `:id` để "new" không bị nuốt.
  static const String productNew = '/products/new';
  static const String productEdit = '/products/:id/edit';

  static String productEditLocation(String id) =>
      '/products/${Uri.encodeComponent(id)}/edit';

  /// Nhập tồn đầu ngày (số lượng bán theo day_key VN).
  static const String morningStock = '/pos/morning-stock';

  /// Màn chào mừng (M-14 / f19). Hiện khi người dùng chưa qua onboarding.
  static const String onboarding = '/onboarding';

  /// Sửa khai báo hộ bất kỳ lúc nào (Truy cập nhanh / Tùy chỉnh). Tái dùng
  /// màn onboarding ở chế độ [BusinessSetupMode.edit]; không nằm trong
  /// `/onboarding*` nên auth_redirect không chặn tài khoản đã thiết lập.
  static const String businessSetup = '/business-setup';
  static const String businessSetupIndustry = '/business-setup/industry';
  static const String businessSetupDone = '/business-setup/done';

  /// M-11 · Thông tin hộ KD — bước 1 / 4.
  static const String onboardingInfo = '/onboarding/info';

  /// M-12 · Chọn ngành hàng — bước 2 / 4. Push modal từ M-11.
  static const String onboardingIndustry = '/onboarding/industry';

  /// M-13 · Hoàn tất thiết lập — bước 4 / 4.
  static const String onboardingDone = '/onboarding/done';

  /// Chỉ đăng ký trong bản debug. Không nằm trong [all] để test route
  /// và bản phát hành không bắt buộc phải có màn này.
  static const String designGallery = '/design-gallery';

  /// Không cần đăng nhập. Mọi route khác bị router guard chặn.
  static const Set<String> public = {
    splash,
    welcome,
    authLogin,
    authRegister,
    registerInfo,
    login,
    loginOtp,
    register,
    registerPin,
    pinForgot,
    pinGate,
    support,
  };

  static bool isPublic(String path) => public.contains(path);

  static bool isOnboarding(String path) =>
      path == onboarding || path.startsWith('$onboarding/');

  static const List<String> all = [
    splash,
    welcome,
    authLogin,
    authRegister,
    registerInfo,
    login,
    loginOtp,
    register,
    registerPin,
    pinForgot,
    pinGate,
    support,
    settingsProfile,
    settingsBank,
    settingsSecurity,
    settingsSupport,
    onboarding,
    businessSetup,
    onboardingInfo,
    onboardingIndustry,
    onboardingDone,
    home,
    notifications,
    sales,
    payment,
    history,
    syncStatus,
    invoices,
    settings,
    guide,
    ledger,
    bankStatements,
    manualExpense,
    reports,
    dailyProfit,
    topProducts,
    cashflow,
    tax,
    taxReturnDraft,
    assistant,
    ocrConfirmation,
    phoneChange,
    pinChange,
    productNew,
    productEdit,
    morningStock,
  ];
}
