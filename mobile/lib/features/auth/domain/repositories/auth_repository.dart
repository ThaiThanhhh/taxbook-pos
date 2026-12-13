import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';

/// Kết quả xin mã xác nhận.
final class OtpChallenge {
  const OtpChallenge({required this.resendAfter, required this.expiresIn});

  final Duration resendAfter;
  final Duration expiresIn;
}

final class VerifyOtpResult {
  const VerifyOtpResult({required this.session, required this.isNewUser});

  final AuthSession session;
  final bool isNewUser;
}

/// Mọi hàm ném [AuthFailure] khi lỗi. Không lưu gì xuống máy: việc đó của
/// `SessionStore` (use case gọi cả hai).
abstract interface class AuthRepository {
  Future<OtpChallenge> requestOtp(String phone);

  Future<VerifyOtpResult> verifyOtp({
    required String phone,
    required String otp,
  });

  /// Chưa có trong hợp đồng API; xem ghi chú ở `AuthRepositoryImpl`.
  Future<AuthSession> register({
    required String phone,
    required String otp,
    required String fullName,
  });

  /// Đổi token mới, giữ nguyên user của [current].
  Future<AuthSession> refresh(AuthSession current);

  Future<void> logout(String refreshToken);
}
