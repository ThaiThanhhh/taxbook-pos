import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Quyết định chuyển hướng theo trạng thái đăng nhập. Hàm thuần (không
/// context, không Riverpod) để test từng nhánh. Trả `null` = ở yên.
///
/// Thứ tự ưu tiên:
/// - Đang mở phiên / mở phiên lỗi → giữ ở `/splash`.
/// - Chưa đăng nhập → chỉ vào route công khai; còn lại về đăng nhập.
/// - Đã đăng nhập, PIN thiết bị CHƯA xác nhận → ép `/pin/gate` (trừ khi
///   đang ở chính route đó, hoặc đang ở route công khai của luồng đăng ký/
///   quên PIN — các luồng đó sẽ `activate()` khi xong).
/// - Đã xác nhận PIN → rời route công khai; chưa thiết lập hộ thì ép
///   `/onboarding`.
String? authRedirect(AsyncValue<AuthState> auth, String location) {
  final state = auth.value;
  if (state == null) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }

  if (!state.isSignedIn) {
    if (location == AppRoutes.splash) return AppRoutes.welcome;
    return AppRoutes.isPublic(location) ? null : AppRoutes.welcome;
  }

  if (!state.localPinVerified) {
    if (location == AppRoutes.pinGate) return null;
    // Splash và các route trung gian của luồng đăng ký / quên PIN được qua.
    // Splash đặc biệt: phải đẩy về gate vì người dùng vừa mở app.
    if (location == AppRoutes.splash) return AppRoutes.pinGate;
    if (AppRoutes.isPublic(location)) return null;
    return AppRoutes.pinGate;
  }

  if (state.checkingHousehold) {
    return location == AppRoutes.onboarding ? null : AppRoutes.onboarding;
  }
  final home = state.householdSetupDone ? AppRoutes.home : AppRoutes.onboarding;
  if (AppRoutes.isPublic(location)) return home;
  // Đã setup xong mà còn đứng ở /onboarding* (race sau đăng ký hoặc
  // bấm "Bỏ qua" cũ) → đẩy về trang chủ.
  if (state.householdSetupDone && AppRoutes.isOnboarding(location)) {
    return AppRoutes.home;
  }
  if (!state.householdSetupDone && !AppRoutes.isOnboarding(location)) {
    return AppRoutes.onboarding;
  }
  return null;
}
