import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Kiểm tra mã xác nhận; đúng thì lưu phiên xuống máy.
///
/// Đăng ký dùng `persist: false`: chưa có tài khoản thật nên KHÔNG ghi phiên
/// xuống máy, tránh tắt app giữa chừng rồi mở lại thành "đã đăng nhập".
final class VerifyOtp {
  const VerifyOtp(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<VerifyOtpResult> call({
    required String phone,
    required String otp,
    bool persist = true,
  }) async {
    final result = await _repository.verifyOtp(phone: phone, otp: otp);
    if (persist) await _store.save(result.session);
    return result;
  }
}

/// Dùng chung để tránh import thừa ở nơi gọi.
typedef SessionResult = AuthSession;
