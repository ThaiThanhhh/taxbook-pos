import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_mask.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Có mạng hay không, cho màn đăng nhập. Chưa biết = coi là chưa có mạng
/// (giống banner đồng bộ). Test override bằng `overrideWithValue`.
final loginOnlineProvider = Provider<bool>(
  (ref) => ref.watch(networkOnlineProvider).value ?? false,
  name: 'loginOnline',
);

/// Rung nhẹ khi đăng nhập thành công. Test override để đếm.
final hapticProvider = Provider<void Function()>(
  (_) =>
      () => HapticFeedback.lightImpact().ignore(),
  name: 'haptic',
);

/// Rung mạnh khi nhập sai mã. Test override để đếm.
final errorHapticProvider = Provider<void Function()>(
  (_) =>
      () => HapticFeedback.heavyImpact().ignore(),
  name: 'errorHaptic',
);

/// Lần xin mã gần nhất: cầu nối từ M-10a sang M-10b. Chỉ ở RAM.
final loginChallengeProvider =
    NotifierProvider<LoginChallengeNotifier, LoginChallenge?>(
      LoginChallengeNotifier.new,
      name: 'loginChallenge',
    );

class LoginChallengeNotifier extends Notifier<LoginChallenge?> {
  @override
  LoginChallenge? build() => null;

  void set(LoginChallenge? value) => state = value;
}

/// Thông tin đăng ký đang chờ xác nhận mã. Chỉ ở RAM; `toString` che hết.
final class RegisterDraft {
  const RegisterDraft({
    required this.fullName,
    required this.acceptedTermsAt,
    this.taxCode,
    this.pin,
  });

  final String fullName;
  final String? taxCode;

  /// PIN 6 số người dùng đặt ở bước đăng ký (chưa qua OTP). Chỉ ở RAM.
  final String? pin;

  /// Lúc người dùng tick đồng ý điều khoản (UTC).
  final DateTime acceptedTermsAt;

  @override
  bool operator ==(Object other) =>
      other is RegisterDraft &&
      other.fullName == fullName &&
      other.taxCode == taxCode &&
      other.pin == pin &&
      other.acceptedTermsAt == acceptedTermsAt;

  @override
  int get hashCode => Object.hash(fullName, taxCode, pin, acceptedTermsAt);

  @override
  String toString() => 'RegisterDraft(***)';
}

/// PIN người dùng nhập ở màn đăng nhập (chưa qua OTP). Chỉ ở RAM.
final class LoginDraft {
  const LoginDraft({required this.phone, required this.pin});

  final String phone;
  final String pin;

  @override
  String toString() => 'LoginDraft(***)';
}

/// Nháp đăng nhập đang chờ OTP. Chỉ ở RAM.
final loginDraftProvider = NotifierProvider<LoginDraftNotifier, LoginDraft?>(
  LoginDraftNotifier.new,
  name: 'loginDraft',
);

class LoginDraftNotifier extends Notifier<LoginDraft?> {
  @override
  LoginDraft? build() => null;

  void set(LoginDraft? value) => state = value;
}

/// Thông tin một lần xin mã: gửi tới số nào, khi nào được gửi lại, khi nào
/// hết hạn. Mọi mốc là UTC (đếm ngược tính từ mốc, không cộng dồn).
///
/// `phone` là số đầy đủ, chỉ nằm trong RAM; `toString` luôn che số.
/// `draft != null` nghĩa là đang đăng ký (bước 2/2), không phải đăng nhập.
final class LoginChallenge {
  const LoginChallenge({
    required this.phone,
    required this.resendAt,
    required this.expiresAt,
    this.draft,
  });

  factory LoginChallenge.fromResponse(
    String phone,
    OtpChallenge response,
    DateTime nowUtc, {
    RegisterDraft? draft,
  }) => LoginChallenge(
    phone: phone,
    resendAt: nowUtc.add(response.resendAfter),
    expiresAt: nowUtc.add(response.expiresIn),
    draft: draft,
  );

  final String phone;
  final DateTime resendAt;
  final DateTime expiresAt;
  final RegisterDraft? draft;

  bool get isRegister => draft != null;

  String get phoneMasked => PhoneMask.mask(phone);

  @override
  bool operator ==(Object other) =>
      other is LoginChallenge &&
      other.phone == phone &&
      other.resendAt == resendAt &&
      other.expiresAt == expiresAt &&
      other.draft == draft;

  @override
  int get hashCode => Object.hash(phone, resendAt, expiresAt, draft);

  @override
  String toString() => 'LoginChallenge($phoneMasked, resendAt: $resendAt)';
}

/// Trạng thái chung của M-10a / M-10b:
/// initial / sending / codeSent / verifying / failure (+ verified).
sealed class LoginStatus {
  const LoginStatus();
}

final class LoginInitial extends LoginStatus {
  const LoginInitial();
}

final class LoginSending extends LoginStatus {
  const LoginSending();
}

final class LoginCodeSent extends LoginStatus {
  const LoginCodeSent(this.challenge);

  final LoginChallenge challenge;

  String get phoneMasked => challenge.phoneMasked;
  DateTime get resendAt => challenge.resendAt;
  DateTime get expiresAt => challenge.expiresAt;
}

final class LoginVerifying extends LoginStatus {
  const LoginVerifying();
}

final class LoginFailure extends LoginStatus {
  const LoginFailure(this.failure);

  final AuthFailure failure;
}

/// Mã đúng, phiên đã lưu. Không còn giữ mã trong state.
final class LoginVerified extends LoginStatus {
  const LoginVerified({required this.isNewUser});

  final bool isNewUser;
}

/// Mã đúng và là số mới → chờ người dùng đặt PIN (M-04) rồi mới tạo tài khoản.
/// Chỉ dùng cho luồng đăng ký; luồng đăng nhập không đi qua trạng thái này.
final class LoginAwaitingPin extends LoginStatus {
  const LoginAwaitingPin();
}

/// Mã đúng (đăng ký), PIN đã đặt → chờ nhập thông tin hộ kinh doanh.
final class LoginAwaitingInfo extends LoginStatus {
  const LoginAwaitingInfo();
}

/// Đăng ký đã qua bước mã, đang chờ đặt PIN. Sống qua lúc chuyển từ màn mã
/// sang màn PIN (màn mã tự hủy). Chỉ ở RAM; token xác nhận không ghi xuống
/// máy; `toString` che hết.
final class RegisterPending {
  const RegisterPending({
    required this.phone,
    required this.draft,
    required this.verificationToken,
  });

  final String phone;
  final RegisterDraft draft;
  final String verificationToken;

  @override
  String toString() => 'RegisterPending(***)';
}

final registerPendingProvider =
    NotifierProvider<RegisterPendingNotifier, RegisterPending?>(
      RegisterPendingNotifier.new,
      name: 'registerPending',
    );

class RegisterPendingNotifier extends Notifier<RegisterPending?> {
  @override
  RegisterPending? build() => null;

  void set(RegisterPending? value) => state = value;
}
