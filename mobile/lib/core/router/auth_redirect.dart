import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Quyết định chuyển hướng theo trạng thái đăng nhập. Hàm thuần (không
/// context, không Riverpod) để test từng nhánh. Trả `null` = ở yên.
///
/// - Đang mở phiên / mở phiên lỗi → giữ ở `/splash` (Splash tự hiện vòng
///   chờ hoặc nút thử lại), kể cả khi mở bằng đường dẫn sâu.
/// - Chưa đăng nhập → chỉ vào được route công khai; còn lại về đăng nhập.
/// - Đã đăng nhập → rời màn đăng nhập/Splash; chưa thiết lập hộ thì ép
///   `/onboarding`.
String? authRedirect(AsyncValue<AuthState> auth, String location) {
  final state = auth.value;
  if (state == null) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }

  if (!state.isSignedIn) {
    if (location == AppRoutes.splash) return AppRoutes.login;
    return AppRoutes.isPublic(location) ? null : AppRoutes.login;
  }

  final home = state.householdSetupDone
      ? AppRoutes.sales
      : AppRoutes.onboarding;
  if (AppRoutes.isPublic(location)) return home;
  if (!state.householdSetupDone && !AppRoutes.isOnboarding(location)) {
    return AppRoutes.onboarding;
  }
  return null;
}
