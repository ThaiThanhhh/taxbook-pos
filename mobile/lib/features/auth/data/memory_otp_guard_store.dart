import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/repositories/otp_guard_store.dart';

/// Bản RAM cho test (và nền tảng không có kho khóa).
final class MemoryOtpGuardStore implements OtpGuardStore {
  MemoryOtpGuardStore();

  final Map<String, OtpGuard> _data = {};
  int writes = 0;

  @override
  Future<OtpGuard> read(String phone) async => _data[phone] ?? OtpGuard.empty;

  @override
  Future<void> save(String phone, OtpGuard guard) async {
    writes++;
    if (guard.isEmpty) {
      _data.remove(phone);
    } else {
      _data[phone] = guard;
    }
  }
}
