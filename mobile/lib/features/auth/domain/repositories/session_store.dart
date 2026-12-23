import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';

/// Nơi lưu phiên trên máy (bản thật: kho khóa hệ điều hành).
abstract interface class SessionStore {
  /// `null` khi chưa đăng nhập, thiếu refresh token, hoặc cache user hỏng.
  Future<AuthSession?> read();

  Future<void> save(AuthSession session);

  /// Xóa phiên. Không đụng dữ liệu bán hàng.
  Future<void> clear();
}

abstract interface class AtomicSessionStore implements SessionStore {
  Future<bool> replaceIfCurrent(AuthSession expected, AuthSession? replacement);
}

extension ConditionalSessionWrite on SessionStore {
  Future<bool> replace(AuthSession expected, AuthSession? replacement) async {
    final store = this;
    if (store is AtomicSessionStore) {
      return store.replaceIfCurrent(expected, replacement);
    }
    final current = await read();
    if (current?.loginId != expected.loginId ||
        current?.refreshToken != expected.refreshToken) {
      return false;
    }
    if (replacement == null) {
      await clear();
    } else {
      await save(replacement);
    }
    return true;
  }
}
