import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Quên PIN: xin mã tới số đăng nhập, rồi đặt PIN mới cùng mã.
///
/// PIN không bao giờ được ghi log hay lưu; hàm chỉ chuyển thẳng cho repo.
final class ResetPin {
  const ResetPin(this._repository);

  final AuthRepository _repository;

  Future<OtpChallenge> request(String phone) =>
      _repository.requestPinReset(phone);

  /// PIN yếu bị chặn ngay ở đây (không tốn một lần gọi mạng, không tiêu mã).
  /// Trả phiên mới — gọi `activate()` để vào thẳng app.
  Future<AuthSession> confirm({
    required String phone,
    required String otp,
    required String newPin,
  }) {
    if (!PinPolicy.isFormat(newPin) || PinPolicy.isWeak(newPin)) {
      throw const PinWeak();
    }
    return _repository.confirmPinReset(phone: phone, otp: otp, newPin: newPin);
  }
}
