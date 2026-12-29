import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';

/// Trạng thái đăng nhập cho UI và router. Token KHÔNG nằm ở đây, chỉ có
/// user: màn hình không cần và không được thấy token.
final class AuthState {
  const AuthState({
    this.user,
    this.loginId,
    this.householdId,
    this.offlineGrace = false,
    this.checkingHousehold = false,
    this.localPinVerified = false,
  });

  const AuthState.signedOut() : this();

  factory AuthState.fromSession(
    AuthSession session, {
    bool offlineGrace = false,
    bool checkingHousehold = false,
    bool localPinVerified = false,
  }) => AuthState(
    user: session.user,
    loginId: session.loginId,
    householdId: session.householdId,
    checkingHousehold: checkingHousehold,
    offlineGrace: offlineGrace,
    localPinVerified: localPinVerified,
  );

  /// `null` = chưa đăng nhập.
  final AuthUser? user;
  final String? loginId;
  final String? householdId;

  /// Token đã hết hạn nhưng chưa làm mới được vì mất mạng; app chạy offline.
  final bool offlineGrace;
  final bool checkingHousehold;

  /// Đã nhập đúng mã PIN trên MÁY NÀY chưa. Mỗi lần mở app / đăng nhập mới
  /// đều là `false`; router ép qua `/pin/gate` cho tới khi nhập đúng PIN.
  /// Đăng ký (đặt PIN xong) và mở phiên sau khi nhập PIN thì bật `true`.
  final bool localPinVerified;

  bool get isSignedIn => user != null;
  bool get householdSetupDone => user?.householdSetupDone ?? false;

  @override
  bool operator ==(Object other) =>
      other is AuthState &&
      other.user == user &&
      other.checkingHousehold == checkingHousehold &&
      other.loginId == loginId &&
      other.householdId == householdId &&
      other.offlineGrace == offlineGrace &&
      other.localPinVerified == localPinVerified;

  @override
  int get hashCode => Object.hash(
    checkingHousehold,
    user,
    loginId,
    householdId,
    offlineGrace,
    localPinVerified,
  );

  @override
  String toString() =>
      'AuthState(user: $user, offlineGrace: $offlineGrace, '
      'pinVerified: $localPinVerified)';
}
