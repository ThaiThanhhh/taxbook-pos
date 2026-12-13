import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Xin mã xác nhận gửi về điện thoại.
final class RequestOtp {
  const RequestOtp(this._repository);

  final AuthRepository _repository;

  Future<OtpChallenge> call(String phone) => _repository.requestOtp(phone);
}
