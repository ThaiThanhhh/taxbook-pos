import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:dt13_pos/features/auth/presentation/utils/register_validators.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Nội dung form M-10d (bước 1/2). Chỉ ở RAM, không có `toString`.
final class RegisterFormState {
  const RegisterFormState({
    this.fullName = '',
    this.phone = '',
    this.taxCode = '',
    this.acceptedTermsAt,
    this.status = const LoginInitial(),
    this.retryAt,
  });

  final String fullName;
  final String phone;
  final String taxCode;

  /// Lúc người dùng tick đồng ý (UTC). `null` = chưa tick.
  final DateTime? acceptedTermsAt;
  final LoginStatus status;

  /// Có giá trị khi bị RateLimited: tới mốc này mới được xin mã lại.
  final DateTime? retryAt;

  bool get accepted => acceptedTermsAt != null;
  bool get isSending => status is LoginSending;
  AuthFailure? get failure {
    final s = status;
    return s is LoginFailure ? s.failure : null;
  }

  bool get phoneExists => failure is PhoneExists;

  String? get nameError => NameValidator.error(fullName);
  String? get phoneError =>
      PhoneValidator.isValid(phone) ? null : PhoneValidator.errorMessage;
  String? get taxError => TaxCodeValidator.error(taxCode);

  /// Đủ điều kiện để bấm "Tiếp tục".
  bool get isValid =>
      nameError == null && phoneError == null && taxError == null && accepted;

  RegisterFormState copyWith({
    String? fullName,
    String? phone,
    String? taxCode,
    DateTime? acceptedTermsAt,
    bool clearAccepted = false,
    LoginStatus? status,
    DateTime? retryAt,
    bool clearRetry = false,
  }) => RegisterFormState(
    fullName: fullName ?? this.fullName,
    phone: phone ?? this.phone,
    taxCode: taxCode ?? this.taxCode,
    acceptedTermsAt: clearAccepted
        ? null
        : (acceptedTermsAt ?? this.acceptedTermsAt),
    status: status ?? this.status,
    retryAt: clearRetry ? null : (retryAt ?? this.retryAt),
  );
}

/// Không autoDispose: bấm ← từ bước 2 về bước 1 thì form vẫn còn nguyên.
/// Được xóa bằng [RegisterFormController.reset] khi đăng ký xong.
final registerFormProvider =
    NotifierProvider<RegisterFormController, RegisterFormState>(
      RegisterFormController.new,
      name: 'registerForm',
    );

class RegisterFormController extends Notifier<RegisterFormState> {
  @override
  RegisterFormState build() => const RegisterFormState();

  // Sửa bất kỳ ô nào thì lỗi gửi mã cũ không còn đúng nữa.
  RegisterFormState _edited(RegisterFormState s) =>
      s.copyWith(status: const LoginInitial(), clearRetry: true);

  void setName(String v) => state = _edited(state.copyWith(fullName: v));
  void setPhone(String v) => state = _edited(state.copyWith(phone: v));
  void setTaxCode(String v) => state = _edited(state.copyWith(taxCode: v));

  /// Còn mã đã gửi và form chưa bị sửa kể từ đó (vd. bấm ← từ bước 2 rồi
  /// "Tiếp tục" ngay): đi thẳng tới bước 2, không gửi thêm SMS.
  bool hasReusableChallenge() {
    final c = ref.read(loginChallengeProvider);
    if (c == null || !c.isRegister || state.status is! LoginCodeSent) {
      return false;
    }
    return c.expiresAt.isAfter(ref.read(clockProvider).nowUtc());
  }

  /// Điền sẵn số từ M-10a, nhưng không ghi đè số người dùng đã gõ.
  void prefillPhone(String? phone) {
    if (phone == null || phone.isEmpty || state.phone.isNotEmpty) return;
    state = state.copyWith(phone: phone);
  }

  /// Tick lưu mốc UTC lúc đồng ý; bỏ tick thì xóa mốc.
  void setAccepted(bool value) {
    final next = value
        ? state.copyWith(acceptedTermsAt: ref.read(clockProvider).nowUtc())
        : state.copyWith(clearAccepted: true);
    state = _edited(next);
  }

  /// Hết thời gian chờ RateLimited.
  void rateLimitElapsed() {
    final f = state.failure;
    if (f is RateLimited) state = _edited(state);
  }

  void reset() => state = const RegisterFormState();

  /// Bước 1: xin mã cho mục đích đăng ký. Bỏ qua khi form chưa hợp lệ, đang
  /// gửi, mất mạng hoặc đang bị giới hạn.
  Future<void> submit() async {
    final s = state;
    if (!s.isValid || s.isSending) return;
    if (s.failure is RateLimited && s.retryAt != null) return;
    if (!ref.read(loginOnlineProvider)) return;

    final phone = PhoneValidator.normalize(s.phone)!;
    final draft = RegisterDraft(
      fullName: NameValidator.normalize(s.fullName),
      taxCode: TaxCodeValidator.clean(s.taxCode),
      acceptedTermsAt: s.acceptedTermsAt!,
    );
    state = s.copyWith(status: const LoginSending(), clearRetry: true);
    try {
      final response = await ref.read(requestOtpProvider)(
        phone,
        purpose: OtpPurpose.register,
      );
      if (!ref.mounted) return;
      final challenge = LoginChallenge.fromResponse(
        phone,
        response,
        ref.read(clockProvider).nowUtc(),
        draft: draft,
      );
      ref.read(loginChallengeProvider.notifier).set(challenge);
      state = state.copyWith(status: LoginCodeSent(challenge));
    } on AuthFailure catch (failure) {
      _fail(failure);
    } on Exception {
      _fail(const Unknown());
    }
  }

  void _fail(AuthFailure failure) {
    if (!ref.mounted) return;
    state = state.copyWith(
      status: LoginFailure(failure),
      retryAt: failure is RateLimited
          ? ref.read(clockProvider).nowUtc().add(failure.retryAfter)
          : null,
      clearRetry: failure is! RateLimited,
    );
  }
}
