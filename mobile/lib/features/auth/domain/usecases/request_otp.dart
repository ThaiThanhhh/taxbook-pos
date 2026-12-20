import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';

/// Xin mã xác nhận gửi về điện thoại.
final class RequestOtp {
  const RequestOtp(this._repository);

  final AuthRepository _repository;

  Future<OtpChallenge> call(
    String phone, {
    OtpChannel channel = OtpChannel.sms,
    OtpPurpose purpose = OtpPurpose.login,
  }) => _repository.requestOtp(phone, channel: channel, purpose: purpose);
}
