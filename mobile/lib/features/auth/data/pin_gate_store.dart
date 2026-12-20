import 'dart:convert';

import 'package:dt13_pos/features/auth/domain/entities/pin_gate.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Lưu [PinGate] theo số điện thoại trong Keystore / Keychain.
abstract interface class PinGateStore {
  Future<PinGate> read(String phone);
  Future<void> save(String phone, PinGate gate);
}

final class SecurePinGateStore implements PinGateStore {
  const SecurePinGateStore();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _prefix = 'dt13_pos.pin_gate.';

  String _key(String phone) => '$_prefix$phone';

  @override
  Future<PinGate> read(String phone) async {
    try {
      final raw = await _storage.read(key: _key(phone));
      if (raw == null) return PinGate.empty;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final until = m['until'] as String?;
      return PinGate(
        wrong: (m['wrong'] as int?) ?? 0,
        lockedUntil: until != null ? DateTime.parse(until).toUtc() : null,
      );
    } on Exception {
      return PinGate.empty;
    }
  }

  @override
  Future<void> save(String phone, PinGate gate) async {
    try {
      await _storage.write(
        key: _key(phone),
        value: jsonEncode({
          'wrong': gate.wrong,
          'until': gate.lockedUntil?.toUtc().toIso8601String(),
        }),
      );
    } on Exception {
      // Lỗi kho khóa: không làm sập app — bảo vệ tốt nhất có thể trong RAM.
    }
  }
}

final class MemoryPinGateStore implements PinGateStore {
  MemoryPinGateStore([Map<String, PinGate>? initial])
    : _map = Map.of(initial ?? const {});

  final Map<String, PinGate> _map;

  @override
  Future<PinGate> read(String phone) async => _map[phone] ?? PinGate.empty;

  @override
  Future<void> save(String phone, PinGate gate) async => _map[phone] = gate;
}
