/// Đường dẫn route dùng chung. Luôn dùng hằng số này, không hard-code chuỗi.
abstract final class AppRoutes {
  static const String splash = '/splash';

  /// M-01 · Nhập số điện thoại. Route công khai.
  static const String login = '/login/phone';

  /// Nhập mã xác nhận. Route công khai (màn hình làm ở PR sau).
  static const String loginOtp = '/login/otp';
  static const String register = '/register';
  static const String pinForgot = '/pin/forgot';

  /// M-30 · Bán hàng. Tên sales giữ nguyên cho code cũ; đường dẫn là /pos.
  static const String sales = '/pos';
  static const String payment = '/payment';
  static const String history = '/history';
  static const String historyDetail = '$history/:id';

  static String historyDetailLocation(String id) =>
      '$history/${Uri.encodeComponent(id)}';
  static const String settings = '/settings';

  /// Form thêm sản phẩm (M-21). Tách khỏi `:id` để "new" không bị nuốt.
  static const String productNew = '/products/new';
  static const String productEdit = '/products/:id/edit';

  static String productEditLocation(String id) =>
      '/products/${Uri.encodeComponent(id)}/edit';

  /// Màn chào mừng (M-14 / f19). Hiện khi người dùng chưa qua onboarding.
  static const String onboarding = '/onboarding';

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
    login,
    loginOtp,
    register,
    pinForgot,
  };

  static bool isPublic(String path) => public.contains(path);

  static bool isOnboarding(String path) =>
      path == onboarding || path.startsWith('$onboarding/');

  static const List<String> all = [
    splash,
    login,
    loginOtp,
    register,
    pinForgot,
    onboarding,
    onboardingInfo,
    onboardingIndustry,
    onboardingDone,
    sales,
    payment,
    history,
    settings,
    productNew,
    productEdit,
  ];
}
