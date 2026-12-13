import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';

/// Phiên đăng nhập: cặp token + hạn của access token + user (cache cục bộ).
final class AuthSession {
  AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.user,
  }) : assert(expiresAt.isUtc, 'expiresAt phải là UTC');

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
  }) => AuthSession(
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    user: user ?? this.user,
  );

  /// KHÔNG in token.
  @override
  String toString() => 'AuthSession(user: $user, expiresAt: $expiresAt)';
}
