import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Làm mới token và lưu lại. Dùng cho interceptor khi gặp 401.
///
/// Ném [SessionExpired] khi máy chủ từ chối (phải đăng nhập lại), hoặc khi
/// không còn phiên trên máy. Lỗi khác (mất mạng) ném nguyên [AuthFailure].
final class RefreshSession {
  const RefreshSession(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<AuthSession> call() async {
    final current = await _store.read();
    if (current == null) throw const SessionExpired();
    final fresh = await _repository.refresh(current);
    await _store.save(fresh);
    return fresh;
  }
}
