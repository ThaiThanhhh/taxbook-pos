import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:uuid/uuid.dart';

/// Phiên đăng nhập: cặp token + hạn của access token + user (cache cục bộ).
final class AuthSession {
  AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.user,
    this.householdId,
    this.role,
    this.rotationPending = false,
    this.householdConfirmed = false,
    String? loginId,
  }) : loginId = loginId ?? const Uuid().v4(),
       assert(expiresAt.isUtc, 'expiresAt phải là UTC');

  /// Local login generation. Unlike JWT sid, survives token rotation.
  final String loginId;
  final String? householdId;
  final String? role;
  final bool rotationPending;

  /// Absent in sessions written before server reconciliation.
  final bool householdConfirmed;

  final String accessToken;
  final String refreshToken;

  /// Hạn của access token, luôn UTC.
  final DateTime expiresAt;
  final AuthUser user;

  /// Còn dùng được không. Chừa [skew] để không gửi token sắp chết đi giữa
  /// đường (đồng hồ máy lệch, mạng chậm).
  bool isAccessValid(
    DateTime nowUtc, {
    Duration skew = const Duration(seconds: 30),
  }) => nowUtc.add(skew).isBefore(expiresAt);

  AuthSession copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    AuthUser? user,
    String? householdId,
    String? role,
    bool? rotationPending,
    bool? householdConfirmed,
  }) => AuthSession(
    loginId: loginId,
    householdId: householdId ?? this.householdId,
    role: role ?? this.role,
    householdConfirmed: householdConfirmed ?? this.householdConfirmed,
    rotationPending: rotationPending ?? this.rotationPending,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    user: user ?? this.user,
  );

  /// KHÔNG in token.
  @override
  String toString() => 'AuthSession(user: $user, expiresAt: $expiresAt)';
}
