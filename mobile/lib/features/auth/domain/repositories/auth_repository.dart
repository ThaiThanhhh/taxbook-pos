import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';

/// Kênh nhận mã: tin nhắn SMS hoặc cuộc gọi đọc mã.
enum OtpChannel { sms, voice }

/// Mã xin để làm gì. `register` làm máy chủ từ chối số đã có tài khoản.
enum OtpPurpose { login, register }

/// Kết quả xin mã xác nhận.
final class OtpChallenge {
  const OtpChallenge({
    required this.resendAfter,
    required this.expiresIn,
    this.attemptsLeft,
  });

  final Duration resendAfter;
  final Duration expiresIn;

  /// Số lần nhập còn lại cho mã mới, theo máy chủ. `null` = máy chủ không nói.
  final int? attemptsLeft;
}

final class VerifyOtpResult {
  const VerifyOtpResult({required this.session, required this.isNewUser});

  final AuthSession session;
  final bool isNewUser;
}

/// Mọi hàm ném [AuthFailure] khi lỗi. Không lưu gì xuống máy: việc đó của
/// `SessionStore` (use case gọi cả hai).
abstract interface class AuthRepository {
  Future<OtpChallenge> requestOtp(
    String phone, {
    OtpChannel channel = OtpChannel.sms,
    OtpPurpose purpose = OtpPurpose.login,
  });

  Future<VerifyOtpResult> verifyOtp({
    required String phone,
    required String otp,
  });

  /// Kiểm SĐT + PIN TRƯỚC khi gửi mã đăng nhập. Ném `PhoneNotFound` nếu số
  /// chưa có tài khoản, `PinInvalid` nếu PIN sai. Màn đăng nhập gộp hai lỗi
  /// này thành một câu để không lộ số nào đã đăng ký.
  Future<void> checkLogin({required String phone, required String pin});

  /// Đăng ký chủ hộ mới SAU KHI [phone] đã xác nhận mã. [verificationToken]
  /// là token của lần xác nhận đó (máy chủ dùng để biết số đã được xác minh).
  /// Ném `PhoneExists` nếu số đã có tài khoản.
  Future<AuthSession> register({
    required String phone,
    required String fullName,
    required DateTime acceptedTermsAt,
    required String verificationToken,
    required String pin,
    String? taxCode,
  });

  /// Đổi token mới, giữ nguyên user của [current].
  Future<AuthSession> refresh(AuthSession current);

  Future<void> logout(String refreshToken);

  /// Báo cho nguồn dữ liệu tài khoản biết chủ hộ đã thiết lập xong (hoặc bỏ
  /// qua) để lần đăng nhập sau vào thẳng trang chủ. Bản thật: máy chủ tự biết
  /// khi hộ được tạo nên không làm gì; bản giả ghi nhớ xuống máy.
  Future<void> markHouseholdSetupDone(AuthSession current);

  /// Đổi mã PIN khi đang đăng nhập: kiểm [currentPin] rồi đặt [newPin]. Không
  /// cần mã SMS (người dùng đã xác minh bằng PIN cũ). Ném `PinInvalid` /
  /// `PinLocked` / `PinWeak`.
  Future<void> changePin(
    AuthSession current, {
    required String currentPin,
    required String newPin,
  });

  /// Quên PIN, bước 1: gửi mã tới [phone]. Không cần đăng nhập.
  Future<OtpChallenge> requestPinReset(String phone);

  /// Quên PIN, bước cuối: mã và PIN mới đi cùng một lần gọi (máy chủ kiểm mã
  /// ở đây). Trả phiên mới cho thiết bị này.
  /// Ném `OtpInvalid` / `OtpExpired` / `OtpLocked` / `PinWeak`.
  Future<AuthSession> confirmPinReset({
    required String phone,
    required String otp,
    required String newPin,
  });

  /// Đổi SĐT, bước 1: kiểm PIN hiện tại rồi gửi mã tới [newPhone]. Cần phiên
  /// đang đăng nhập. Ném `PinInvalid` / `PinLocked` / `PhoneExists`.
  Future<OtpChallenge> requestPhoneChange(
    AuthSession current, {
    required String newPhone,
    required String currentPin,
  });

  /// Đổi SĐT, bước cuối. Máy chủ đăng xuất mọi thiết bị khác và trả phiên MỚI
  /// cho thiết bị này (user mang số mới).
  Future<AuthSession> confirmPhoneChange(
    AuthSession current, {
    required String newPhone,
    required String otp,
  });
}
