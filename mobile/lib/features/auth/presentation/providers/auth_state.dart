import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';

/// Trạng thái đăng nhập cho UI và router. Token KHÔNG nằm ở đây, chỉ có
/// user: màn hình không cần và không được thấy token.
final class AuthState {
  const AuthState({this.user, this.offlineGrace = false});

  const AuthState.signedOut() : this();

  factory AuthState.fromSession(
    AuthSession session, {
    bool offlineGrace = false,
  }) => AuthState(user: session.user, offlineGrace: offlineGrace);

  /// `null` = chưa đăng nhập.
  final AuthUser? user;

  /// Token đã hết hạn nhưng chưa làm mới được vì mất mạng; app chạy offline.
  final bool offlineGrace;

  bool get isSignedIn => user != null;
  bool get householdSetupDone => user?.householdSetupDone ?? false;

  @override
  bool operator ==(Object other) =>
      other is AuthState &&
      other.user == user &&
      other.offlineGrace == offlineGrace;

  @override
  int get hashCode => Object.hash(user, offlineGrace);

  @override
  String toString() => 'AuthState(user: $user, offlineGrace: $offlineGrace)';
}
