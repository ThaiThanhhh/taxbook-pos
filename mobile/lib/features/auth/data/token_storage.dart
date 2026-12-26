import 'dart:convert';

import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/auth/data/dto/auth_dtos.dart';
import 'package:dt13_pos/features/auth/domain/entities/access_identity.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Phiên đăng nhập lưu bằng Keystore / Keychain. KHÔNG dùng SharedPreferences.
///
/// Network and Auth read the same secure session envelope. No token logging.
final class AuthTokenStorage implements ScopedTokenStorage, AtomicSessionStore {
  const AuthTokenStorage({
    bool allowFakeAuth = false,
    this._storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  }) : _allowFakeAuth = allowFakeAuth;

  static const String accessTokenKey = 'dt13_pos.access_token';
  static const String refreshTokenKey = 'dt13_pos.refresh_token';
  static const String expiresAtKey = 'dt13_pos.expires_at';
  static const String userKey = 'dt13_pos.user';

  final FlutterSecureStorage _storage;
  final bool _allowFakeAuth;

  // Serialize compare-and-swap across provider instances, not the HTTP call.
  static Future<void> _tail = Future<void>.value();
  Future<T> _locked<T>(Future<T> Function() action) {
    final result = _tail.then<T>((_) async {
      try {
        return await action();
      } on SessionChanged {
        rethrow;
      } on Exception {
        throw const SessionStorageFailure();
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<BearerSnapshot?> readBearer() async {
    final session = await read();
    if (session == null) return null;
    return (access: session.accessToken, loginId: session.loginId);
  }

  @override
  Future<String?> readAccessToken() async => (await readBearer())?.access;

  @override
  Future<void> saveAccessToken(String token) async {
    if (token != await readAccessToken()) throw const SessionStorageFailure();
  }

  @override
  Future<AuthSession?> read() => _locked(_read);

  Future<AuthSession?> _read() async {
    final raw = await _storage.read(key: userKey);
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final legacy = !data.containsKey('version');
      if (!legacy && data['version'] != 2) return null;
      final access = legacy
          ? await _storage.read(key: accessTokenKey)
          : data['access'] as String?;
      final refresh = legacy
          ? await _storage.read(key: refreshTokenKey)
          : data['refresh'] as String?;
      final expires = legacy
          ? await _storage.read(key: expiresAtKey)
          : data['expires'] as String?;
      if (!_allowFakeAuth &&
          (access?.startsWith('fake-access-') == true ||
              refresh?.startsWith('fake-refresh-') == true)) {
        await _clear();
        return null;
      }
      if (access == null ||
          access.isEmpty ||
          refresh == null ||
          refresh.isEmpty ||
          expires == null) {
        return null;
      }
      final user = UserDto.fromJson(
        legacy ? data : data['user'] as Map<String, dynamic>,
      ).toDomain();
      final identity = accessIdentity(access);
      final household = legacy
          ? identity?.household
          : data['household'] as String?;
      final role = legacy ? identity?.role : data['role'] as String?;
      if (identity != null &&
          (identity.account != user.id ||
              (household != null && identity.household != household) ||
              (role != null && identity.role != role))) {
        return null;
      }
      final session = AuthSession(
        accessToken: access,
        refreshToken: refresh,
        expiresAt: DateTime.parse(expires).toUtc(),
        user: user,
        householdId: household,
        role: role,
        loginId: legacy ? null : data['login'] as String,
        householdConfirmed: !legacy && data['householdConfirmed'] == true,
        rotationPending: legacy ? false : data['pending'] as bool,
      );
      if (legacy) {
        await _write(session);
        await _cleanLegacy();
      }
      return session;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  // One secure value is the commit point for the complete token pair.
  Future<void> _write(AuthSession session) async {
    await _storage.write(
      key: userKey,
      value: jsonEncode({
        'version': 2,
        'login': session.loginId,
        'pending': session.rotationPending,
        'householdConfirmed': session.householdConfirmed,
        'access': session.accessToken,
        'refresh': session.refreshToken,
        'expires': session.expiresAt.toIso8601String(),
        'household': session.householdId,
        'role': session.role,
        'user': UserDto.fromDomain(session.user).toJson(),
      }),
    );
  }

  Future<void> _cleanLegacy() async {
    for (final key in [accessTokenKey, refreshTokenKey, expiresAtKey]) {
      await _storage.delete(key: key);
    }
  }

  @override
  Future<void> save(AuthSession session) => _locked(() async {
    await _write(session);
    await _cleanLegacy();
  });

  /// Merge only backend status under the same lock as rotation. Never
  /// replace credentials, even while a refresh is in flight.
  Future<void> confirmHousehold(AuthSession expected, bool done) =>
      _locked(() async {
        final current = await _read();
        if (current == null ||
            current.loginId != expected.loginId ||
            current.user.id != expected.user.id ||
            current.householdId != expected.householdId ||
            current.role != 'OWNER' ||
            !current.user.isOwner) {
          throw const SessionChanged();
        }
        await _write(
          current.copyWith(
            householdConfirmed: true,
            user: current.user.copyWith(householdSetupDone: done),
          ),
        );
      });

  @override
  Future<bool> replaceIfCurrent(
    AuthSession expected,
    AuthSession? replacement,
  ) => _locked(() async {
    final current = await _read();
    if (current == null ||
        current.loginId != expected.loginId ||
        current.refreshToken != expected.refreshToken ||
        current.rotationPending != expected.rotationPending) {
      return false;
    }
    if (replacement == null) {
      await _clear();
    } else {
      // A concurrent profile-only update must survive a token rotation.
      await _write(
        expected.rotationPending || replacement.rotationPending
            ? replacement.copyWith(
                user: current.user,
                householdConfirmed: current.householdConfirmed,
              )
            : replacement,
      );
    }
    return true;
  });

  Future<void> _clear() async {
    await _storage.delete(key: userKey);
    await _cleanLegacy();
  }

  @override
  Future<void> clear() => _locked(_clear);
}
