import 'dart:convert';

import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/repositories/otp_guard_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Số lần nhập sai + mốc hết khóa, lưu bằng Keystore / Keychain (KHÔNG dùng
/// SharedPreferences). Kill app rồi mở lại vẫn còn khóa.
///
/// Khóa lưu theo SĐT đã băm một chiều, nên không có số điện thoại thật trong
/// tên khóa. Giá trị chỉ gồm số lần và mốc UTC. Không log gì.
final class SecureOtpGuardStore implements OtpGuardStore {
  const SecureOtpGuardStore({
    this._storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  });

  static const String keyPrefix = 'dt13_pos.otp_guard.';

  final FlutterSecureStorage _storage;

  /// FNV-1a 64 bit, đủ để tách khóa theo số; không dùng để bảo mật.
  static String keyFor(String phone) {
    var h = 0xcbf29ce484222325;
    for (final unit in phone.codeUnits) {
      h = (h ^ unit) * 0x100000001b3;
    }
    return '$keyPrefix${h.toUnsigned(64).toRadixString(16)}';
  }

  @override
  Future<OtpGuard> read(String phone) async {
    try {
      final raw = await _storage.read(key: keyFor(phone));
      if (raw == null) return OtpGuard.empty;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final used = map['used'];
      final retry = map['retryAt'];
      return OtpGuard(
        used: used is int && used >= 0 ? used : 0,
        retryAt: retry is String ? DateTime.tryParse(retry)?.toUtc() : null,
      );
    } on Exception {
      // Kho hỏng: máy chủ vẫn là nơi quyết định cuối.
      return OtpGuard.empty;
    } on TypeError {
      return OtpGuard.empty;
    }
  }

  @override
  Future<void> save(String phone, OtpGuard guard) async {
    final key = keyFor(phone);
    try {
      if (guard.isEmpty) {
        await _storage.delete(key: key);
        return;
      }
      await _storage.write(
        key: key,
        value: jsonEncode({
          'used': guard.used,
          'retryAt': guard.retryAt?.toUtc().toIso8601String(),
        }),
      );
    } on Exception {
      // Không ghi được thì thôi; không chặn luồng đăng nhập.
    }
  }
}
