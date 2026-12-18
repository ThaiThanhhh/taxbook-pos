import 'dart:convert';

import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/auth/data/dto/auth_dtos.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Phiên đăng nhập lưu bằng Keystore / Keychain. KHÔNG dùng SharedPreferences.
///
/// Một lớp, hai vai: [TokenStorage] cho interceptor (chỉ đọc access token mỗi
/// request) và [SessionStore] cho domain (cả phiên). Không cache RAM, không log.
final class AuthTokenStorage implements TokenStorage, SessionStore {
  const AuthTokenStorage({
    this._storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  });

  static const String accessTokenKey = 'dt13_pos.access_token';
  static const String refreshTokenKey = 'dt13_pos.refresh_token';
  static const String expiresAtKey = 'dt13_pos.expires_at';
  static const String userKey = 'dt13_pos.user';

  static const List<String> _allKeys = [
    accessTokenKey,
    refreshTokenKey,
    expiresAtKey,
    userKey,
  ];

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readAccessToken() => _storage.read(key: accessTokenKey);

  @override
  Future<void> saveAccessToken(String token) =>
      _storage.write(key: accessTokenKey, value: token);

  @override
  Future<AuthSession?> read() async {
    final access = await _storage.read(key: accessTokenKey);
    final refresh = await _storage.read(key: refreshTokenKey);
    final expires = await _storage.read(key: expiresAtKey);
    final user = await _storage.read(key: userKey);
    if (access == null || refresh == null || expires == null || user == null) {
      return null;
    }
    try {
      return AuthSession(
        accessToken: access,
        refreshToken: refresh,
        expiresAt: DateTime.parse(expires).toUtc(),
        user: UserDto.fromJson(
          jsonDecode(user) as Map<String, dynamic>,
        ).toDomain(),
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  /// Ghi access token cuối cùng: nếu app chết giữa chừng thì [read] vẫn thấy
  /// thiếu/cũ rõ ràng thay vì một phiên nửa mới nửa cũ có token hợp lệ.
  @override
  Future<void> save(AuthSession session) async {
    await _storage.write(
      key: userKey,
      value: jsonEncode(UserDto.fromDomain(session.user).toJson()),
    );
    await _storage.write(
      key: expiresAtKey,
      value: session.expiresAt.toUtc().toIso8601String(),
    );
    await _storage.write(key: refreshTokenKey, value: session.refreshToken);
    await _storage.write(key: accessTokenKey, value: session.accessToken);
  }

  /// Chỉ xóa 4 khóa của phiên, không `deleteAll` (khóa khác như cài đặt
  /// ngân hàng phải còn).
  @override
  Future<void> clear() async {
    for (final key in _allKeys) {
      await _storage.delete(key: key);
    }
  }
}
