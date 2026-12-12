/// Đường dẫn route dùng chung. Luôn dùng hằng số này, không hard-code chuỗi.
abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String sales = '/sales';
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

  /// Chỉ đăng ký trong bản debug. Không nằm trong [all] để test route
  /// và bản phát hành không bắt buộc phải có màn này.
  static const String designGallery = '/design-gallery';

  static const List<String> all = [
    splash,
    login,
    onboarding,
    sales,
    payment,
    history,
    settings,
    productNew,
    productEdit,
  ];
}
