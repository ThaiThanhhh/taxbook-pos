import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Đăng ký chủ hộ mới (sau khi xác nhận số điện thoại) và lưu phiên.
///
/// [verificationToken] là token của lần xác nhận mã vừa xong, giữ trong RAM.
/// [pin] là mã PIN 6 số người dùng vừa đặt; chỉ đi qua hàm này, không lưu.
final class Register {
  const Register(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<AuthSession> call({
    required String phone,
    required String fullName,
    required DateTime acceptedTermsAt,
    required String verificationToken,
    required String pin,
    String? taxCode,
  }) async {
    final session = await _repository.register(
      phone: phone,
      fullName: fullName,
      taxCode: taxCode,
      acceptedTermsAt: acceptedTermsAt,
      verificationToken: verificationToken,
      pin: pin,
    );
    await _store.save(session);
    return session;
  }
}
