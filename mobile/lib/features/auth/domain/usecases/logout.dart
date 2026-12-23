import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Đăng xuất. Luôn xóa phiên trên máy, kể cả khi báo máy chủ thất bại
/// (đang offline vẫn phải thoát được). Không đụng đơn hàng trong DB.
final class Logout {
  const Logout(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<void> call({String? loginId}) async {
    final session = await _store.read();
    if (session == null || (loginId != null && session.loginId != loginId)) {
      return;
    }
    var current = session;
    while (!await _store.replace(current, null)) {
      final latest = await _store.read();
      if (latest == null || latest.loginId != session.loginId) return;
      current = latest;
    }
    try {
      // The old credential identifies the same server-side family even when
      // rotation was already sent but its response was lost.
      await _repository.logout(current.refreshToken);
    } on AuthFailure {
      // Bỏ qua: máy chủ sẽ tự hết hạn refresh token.
    }
  }
}
