import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:dt13_pos/features/auth/domain/usecases/refresh_session.dart';

/// Kết quả mở lại app.
sealed class RestoreResult {
  const RestoreResult();
}

/// Không có phiên dùng được → màn đăng nhập.
final class RestoreSignedOut extends RestoreResult {
  const RestoreSignedOut();
}

/// Có phiên. [offlineGrace] = true: token đã hết hạn nhưng chưa làm mới được
/// (mất mạng), cho vào app ở chế độ offline.
final class RestoreSignedIn extends RestoreResult {
  const RestoreSignedIn(this.session, {this.offlineGrace = false});

  final AuthSession session;
  final bool offlineGrace;
}

/// Mở app: quyết định còn phiên hay không.
///
/// 1. Không có phiên/refresh token → [RestoreSignedOut].
/// 2. Token còn hạn → dùng luôn, user lấy từ cache.
/// 3. Hết hạn → refresh. OK: lưu token mới. [SessionExpired]: xóa phiên →
///    [RestoreSignedOut]. Lỗi khác (mất mạng, máy chủ lỗi): vào offline
///    ([RestoreSignedIn.offlineGrace]); không đá người dùng ra chỉ vì mạng.
final class RestoreSession {
  const RestoreSession(this._repository, this._store, this._nowUtc);

  final AuthRepository _repository;
  final SessionStore _store;
  final DateTime Function() _nowUtc;

  Future<RestoreResult> call() async {
    final session = await _store.read();
    if (session == null || session.refreshToken.isEmpty) {
      return const RestoreSignedOut();
    }
    final refresh = RefreshSession(_repository, _store);
    final inFlight = refresh.inFlightFor(session.loginId);
    if (inFlight == null &&
        !session.rotationPending &&
        session.isAccessValid(_nowUtc())) {
      return RestoreSignedIn(session);
    }

    try {
      final fresh = await (inFlight ?? refresh(
        loginId: session.loginId,
        access: session.accessToken,
      ));
      return RestoreSignedIn(fresh);
    } on SessionExpired {
      return const RestoreSignedOut();
    } on AuthFailure {
      final latest = await _store.read();
      if (latest == null) return const RestoreSignedOut();
      return RestoreSignedIn(
        latest,
        offlineGrace: latest.loginId == session.loginId,
      );
    }
  }
}
