import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Một tài khoản của bản đăng nhập GIẢ (chỉ dev). Máy chủ thật không dùng.
final class FakeAccount {
  const FakeAccount({
    required this.phone,
    this.fullName = '',
    this.pin,
    this.setupDone = false,
  });

  factory FakeAccount.fromJson(Map<String, dynamic> json) => FakeAccount(
    phone: json['phone'] as String,
    fullName: (json['fullName'] as String?) ?? '',
    pin: json['pin'] as String?,
    setupDone: (json['setupDone'] as bool?) ?? false,
  );

  final String phone;
  final String fullName;

  /// `null` = chưa đặt PIN (dùng PIN giả mặc định).
  final String? pin;

  /// Đã thiết lập hộ kinh doanh → đăng nhập vào thẳng trang chủ.
  final bool setupDone;

  Map<String, dynamic> toJson() => {
    'phone': phone,
    'fullName': fullName,
    'pin': pin,
    'setupDone': setupDone,
  };
}

/// Nơi bản đăng nhập giả nhớ các số đã đăng ký, để tắt/mở lại app vẫn đăng
/// nhập được thay vì bị coi là "số mới" và đẩy sang đăng ký.
abstract interface class FakeAccountStore {
  Future<List<FakeAccount>> load();
  Future<void> save(List<FakeAccount> accounts);
}

/// Bản RAM (mặc định, dùng cho test).
final class MemoryFakeAccountStore implements FakeAccountStore {
  MemoryFakeAccountStore([List<FakeAccount> initial = const []])
    : _items = List.of(initial);

  List<FakeAccount> _items;

  @override
  Future<List<FakeAccount>> load() async => List.of(_items);

  @override
  Future<void> save(List<FakeAccount> accounts) async {
    _items = List.of(accounts);
  }
}

/// Bản lưu trong Keystore / Keychain. Chỉ dùng ở flavor dev với
/// `ENABLE_FAKE_AUTH=true`; PIN giả nằm ở đây chỉ để thử luồng.
///
/// Lỗi đọc/ghi (kho hỏng, chưa có plugin khi chạy test) được nuốt: bản giả
/// quay về "chưa có tài khoản nào" thay vì làm sập app.
final class SecureFakeAccountStore implements FakeAccountStore {
  const SecureFakeAccountStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'dev_fake_accounts_v1';

  @override
  Future<List<FakeAccount>> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final e in list) FakeAccount.fromJson(e as Map<String, dynamic>),
      ];
    } on Exception {
      return const [];
    }
  }

  @override
  Future<void> save(List<FakeAccount> accounts) async {
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode([for (final a in accounts) a.toJson()]),
      );
    } on Exception {
      // Không lưu được thì lần sau phải đăng ký lại; không ảnh hưởng luồng.
    }
  }
}
