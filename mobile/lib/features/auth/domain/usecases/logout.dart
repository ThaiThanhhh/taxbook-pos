import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Đăng xuất. Luôn xóa phiên trên máy, kể cả khi báo máy chủ thất bại
/// (đang offline vẫn phải thoát được). Không đụng đơn hàng trong DB.
final class Logout {
  const Logout(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<void> call() async {
    final session = await _store.read();
    try {
      if (session != null) await _repository.logout(session.refreshToken);
    } on AuthFailure {
      // Bỏ qua: máy chủ sẽ tự hết hạn refresh token.
    } finally {
      await _store.clear();
    }
  }
}
