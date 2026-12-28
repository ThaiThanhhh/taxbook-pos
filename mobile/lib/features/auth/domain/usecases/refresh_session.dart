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

  static final _flights = Expando<Map<String, Future<AuthSession>>>();

  /// A restore of the same login must wait for a rotation already in flight,
  /// including stores that do not persist the tentative rotation marker.
  Future<AuthSession>? inFlightFor(String loginId) => _flights[_store]?[loginId];

  Future<AuthSession> call({String? loginId, String? access}) async {
    final current = await _store.read();
    if (current == null) throw const SessionExpired();
    if (loginId != null && loginId != current.loginId) {
      throw const SessionChanged();
    }
    if (access != null && current.accessToken != access) return current;
    final flights = _flights[_store] ??= {};
    return flights.putIfAbsent(
      current.loginId,
      () => _rotate(current).whenComplete(() {
        flights.removeWhere((key, _) => key == current.loginId);
      }),
    );
  }

  Future<AuthSession> _rotate(AuthSession current) async {
    if (current.rotationPending) throw const RotationUncertain();
    // Persist intent before sending: a crash or ambiguous response must not
    // replay a possibly consumed refresh token, even after app restart.
    final pending = _store is AtomicSessionStore
        ? current.copyWith(rotationPending: true)
        : current;
    if (!identical(pending, current) &&
        !await _store.replace(current, pending)) {
      throw const SessionChanged();
    }
    try {
      final rotated = await _repository.refresh(current);
      // Rotation changes credentials, not the login generation (also for Fake Auth).
      final fresh = current.copyWith(
        accessToken: rotated.accessToken,
        refreshToken: rotated.refreshToken,
        expiresAt: rotated.expiresAt,
        householdId: rotated.householdId,
        role: rotated.role,
      );
      if (!await _store.replace(pending, fresh)) throw const SessionChanged();
      // The atomic store may have merged a newer profile during rotation.
      final saved = await _store.read();
      if (saved == null || saved.loginId != current.loginId) {
        throw const SessionChanged();
      }
      return saved;
    } on SessionExpired {
      if (!await _store.replace(pending, null)) throw const SessionChanged();
      rethrow;
    } on Offline {
      if (!identical(pending, current) &&
          !await _store.replace(pending, current)) {
        throw const SessionChanged();
      }
      rethrow;
    }
  }
}
