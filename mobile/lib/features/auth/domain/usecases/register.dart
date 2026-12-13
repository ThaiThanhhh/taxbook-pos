import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';

/// Đăng ký chủ hộ mới (sau khi xác nhận số điện thoại) và lưu phiên.
final class Register {
  const Register(this._repository, this._store);

  final AuthRepository _repository;
  final SessionStore _store;

  Future<AuthSession> call({
    required String phone,
    required String otp,
    required String fullName,
  }) async {
    final session = await _repository.register(
      phone: phone,
      otp: otp,
      fullName: fullName,
    );
    await _store.save(session);
    return session;
  }
}
