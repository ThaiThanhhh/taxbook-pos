import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';

/// Nơi lưu phiên trên máy (bản thật: kho khóa hệ điều hành).
abstract interface class SessionStore {
  /// `null` khi chưa đăng nhập, thiếu refresh token, hoặc cache user hỏng.
  Future<AuthSession?> read();

  Future<void> save(AuthSession session);

  /// Xóa phiên. Không đụng dữ liệu bán hàng.
  Future<void> clear();
}
