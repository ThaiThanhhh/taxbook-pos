import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Kiểm SĐT + PIN trước khi xin mã đăng nhập. Ném `PhoneNotFound` /
/// `PinInvalid` khi không khớp.
final class CheckLogin {
  const CheckLogin(this._repository);

  final AuthRepository _repository;

  Future<void> call({required String phone, required String pin}) =>
      _repository.checkLogin(phone: phone, pin: pin);
}
