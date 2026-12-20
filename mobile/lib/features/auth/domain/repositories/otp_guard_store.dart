import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';

/// Nơi lưu [OtpGuard] theo số điện thoại (bản thật: kho khóa hệ điều hành).
abstract interface class OtpGuardStore {
  /// Chưa có gì → [OtpGuard.empty]. Không bao giờ ném lỗi đọc: hỏng thì
  /// trả [OtpGuard.empty] (máy chủ vẫn là nơi quyết định cuối).
  Future<OtpGuard> read(String phone);

  /// Ghi; [OtpGuard.empty] nghĩa là xóa mục của số này.
  Future<void> save(String phone, OtpGuard guard);
}
