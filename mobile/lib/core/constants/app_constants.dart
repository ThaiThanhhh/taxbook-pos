/// Hằng số dùng chung toàn app. Không đặt hằng số nghiệp vụ/thuế ở đây —
/// tham số thuế lấy từ `config/tax/` (xem PROJECT_STRUCTURE.md).
abstract final class AppConstants {
  static const String appName = 'ĐT13 POS';

  /// Phiên bản hiện trên Splash; build đặt bằng --dart-define=APP_VERSION=x.y.z
  /// (giữ khớp pubspec; có thể đổi sang package_info_plus ở PR sau).
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '0.1.0',
  );

  /// Splash hiện tối thiểu chừng này để không nháy màn hình.
  static const Duration splashMinDuration = Duration(milliseconds: 600);

  static const Duration connectTimeout = Duration(seconds: 10);
  static const Duration receiveTimeout = Duration(seconds: 20);
  static const Duration sendTimeout = Duration(seconds: 20);
}
