import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:json_annotation/json_annotation.dart';

part 'auth_dtos.g.dart';

// Tên trường khớp hợp đồng (camelCase). DTO không có toString tùy chỉnh và
// không bao giờ được log: chứa token và số điện thoại.

@JsonSerializable()
final class OtpRequestDto {
  const OtpRequestDto({
    required this.phone,
    this.channel = 'sms',
    this.purpose,
  });

  final String phone;
  final String channel;

  /// Chỉ gửi khi đăng ký (`"register"`); đăng nhập giữ nguyên hợp đồng cũ.
  @JsonKey(includeIfNull: false)
  final String? purpose;

  Map<String, dynamic> toJson() => _$OtpRequestDtoToJson(this);
}

@JsonSerializable(includeIfNull: false)
final class RegisterRequestDto {
  const RegisterRequestDto({
    required this.phone,
    required this.fullName,
    required this.acceptedTermsAt,
    required this.pin,
    this.taxCode,
  });

  final String phone;
  final String fullName;

  /// Mã PIN 6 số do người dùng đặt khi đăng ký.
  final String pin;

  /// Rỗng thì không gửi trường này.
  final String? taxCode;

  /// UTC, ISO-8601.
  final String acceptedTermsAt;

  Map<String, dynamic> toJson() => _$RegisterRequestDtoToJson(this);
}

@JsonSerializable(createToJson: false)
final class OtpRequestResponseDto {
  const OtpRequestResponseDto({
    required this.resendAfterSec,
    required this.expiresInSec,
    this.attemptsLeft,
  });

  factory OtpRequestResponseDto.fromJson(Map<String, dynamic> json) =>
      _$OtpRequestResponseDtoFromJson(json);

  final int resendAfterSec;
  final int expiresInSec;
  final int? attemptsLeft;
}

@JsonSerializable()
final class VerifyOtpRequestDto {
  const VerifyOtpRequestDto({required this.phone, required this.otp});

  final String phone;
  final String otp;

  Map<String, dynamic> toJson() => _$VerifyOtpRequestDtoToJson(this);
}

@JsonSerializable()
final class UserDto {
  const UserDto({
    required this.id,
    required this.phone,
    this.fullName = '',
    this.householdSetupDone = false,
    this.isOwner = true,
  });

  factory UserDto.fromJson(Map<String, dynamic> json) =>
      _$UserDtoFromJson(json);

  factory UserDto.fromDomain(AuthUser user) => UserDto(
    id: user.id,
    phone: user.phone,
    fullName: user.fullName,
    householdSetupDone: user.householdSetupDone,
    isOwner: user.isOwner,
  );

  final String id;
  final String phone;
  @JsonKey(defaultValue: '')
  final String fullName;
  @JsonKey(defaultValue: false)
  final bool householdSetupDone;

  /// Máy chủ cũ không trả role → mặc định true (tài khoản này là chủ hộ).
  @JsonKey(defaultValue: true)
  final bool isOwner;

  Map<String, dynamic> toJson() => _$UserDtoToJson(this);

  AuthUser toDomain() => AuthUser(
    id: id,
    phone: phone,
    fullName: fullName,
    householdSetupDone: householdSetupDone,
    isOwner: isOwner,
  );
}

@JsonSerializable(createToJson: false, explicitToJson: true)
final class VerifyOtpResponseDto {
  const VerifyOtpResponseDto({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
    required this.user,
    this.isNewUser = false,
  });

  factory VerifyOtpResponseDto.fromJson(Map<String, dynamic> json) =>
      _$VerifyOtpResponseDtoFromJson(json);

  final String accessToken;
  final String refreshToken;

  /// Số giây access token còn sống.
  final int expiresIn;
  @JsonKey(defaultValue: false)
  final bool isNewUser;
  final UserDto user;
}

@JsonSerializable()
final class RefreshRequestDto {
  const RefreshRequestDto({required this.refreshToken});

  final String refreshToken;

  Map<String, dynamic> toJson() => _$RefreshRequestDtoToJson(this);
}

@JsonSerializable(createToJson: false)
final class RefreshResponseDto {
  const RefreshResponseDto({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresIn,
  });

  factory RefreshResponseDto.fromJson(Map<String, dynamic> json) =>
      _$RefreshResponseDtoFromJson(json);

  final String accessToken;
  final String refreshToken;
  final int expiresIn;
}

// ── Quên PIN / đổi SĐT ─────────────────────────────────────────────────
// Các DTO dưới đây chứa PIN và mã: viết tay, KHÔNG có toString, không log.

final class PinResetRequestDto {
  const PinResetRequestDto({required this.phone});

  final String phone;

  Map<String, dynamic> toJson() => {'phone': phone};
}

final class PinResetConfirmDto {
  const PinResetConfirmDto({
    required this.phone,
    required this.otp,
    required this.newPin,
  });

  final String phone;
  final String otp;
  final String newPin;

  Map<String, dynamic> toJson() => {
    'phone': phone,
    'otp': otp,
    'newPin': newPin,
  };
}

final class PinChangeRequestDto {
  const PinChangeRequestDto({required this.currentPin, required this.newPin});

  final String currentPin;
  final String newPin;

  Map<String, dynamic> toJson() => {'currentPin': currentPin, 'newPin': newPin};
}

final class PhoneChangeRequestDto {
  const PhoneChangeRequestDto({
    required this.newPhone,
    required this.currentPin,
  });

  final String newPhone;
  final String currentPin;

  Map<String, dynamic> toJson() => {
    'newPhone': newPhone,
    'currentPin': currentPin,
  };
}

final class PhoneChangeConfirmDto {
  const PhoneChangeConfirmDto({required this.newPhone, required this.otp});

  final String newPhone;
  final String otp;

  Map<String, dynamic> toJson() => {'newPhone': newPhone, 'otp': otp};
}
