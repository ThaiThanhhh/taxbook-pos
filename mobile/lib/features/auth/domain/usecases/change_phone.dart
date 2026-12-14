import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Đổi SĐT đăng nhập. Cần phiên đang đăng nhập (lấy từ kho phiên).
///
/// Bước cuối lưu phiên MỚI máy chủ trả về (mang số mới); thiết bị khác bị
/// máy chủ đăng xuất. [currentPin] chỉ đi qua hàm này, không được lưu.
final class ChangePhone {
  const ChangePhone(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<OtpChallenge> request({
    required String newPhone,
    required String currentPin,
  }) async {
    final current = await _store.read();
    if (current == null) throw const SessionExpired();
    if (newPhone == current.user.phone) throw const PhoneExists();
    return _repository.requestPhoneChange(
      current,
      newPhone: newPhone,
      currentPin: currentPin,
    );
  }

  Future<AuthSession> confirm({
    required String newPhone,
    required String otp,
  }) async {
    final current = await _store.read();
    if (current == null) throw const SessionExpired();
    final fresh = await _repository.confirmPhoneChange(
      current,
      newPhone: newPhone,
      otp: otp,
    );
    await _store.save(fresh);
    return fresh;
  }
}
