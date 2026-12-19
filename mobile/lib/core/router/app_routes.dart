/// Đường dẫn route dùng chung. Luôn dùng hằng số này, không hard-code chuỗi.
abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String welcome = '/welcome';
  static const String onboarding = '/onboarding';
  static const String home = '/home';
  static const String notifications = '/notifications';
  static const String sales = '/sales';
  static const String ledger = '/ledger';
  static const String reports = '/reports';
  static const String tax = '/tax';
  static const String payment = '/payment';
  static const String history = '/history';
  static const String settings = '/settings';
  static const String guide = '/guide';
  static const String assistant = '/assistant';
  static const String ocrConfirmation = '/ocr-confirmation';
  static const String dailyProfit = '/reports/daily-profit';
  static const String topProducts = '/reports/top-products';
  static const String taxReturnDraft = '/tax/return-draft';
  static const String bankStatements = '/ledger/bank-statements';

  /// Chỉ đăng ký trong bản debug. Không nằm trong [all] để test route
  /// và bản phát hành không bắt buộc phải có màn này.
  static const String designGallery = '/design-gallery';

  static const List<String> all = [
    splash,
    login,
    welcome,
    onboarding,
    home,
    notifications,
    sales,
    ledger,
    reports,
    tax,
    payment,
    history,
    settings,
    guide,
    assistant,
    dailyProfit,
    topProducts,
    taxReturnDraft,
    bankStatements,
  ];
}
