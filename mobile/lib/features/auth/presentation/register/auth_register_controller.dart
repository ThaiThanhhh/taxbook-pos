import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/firebase_registration_failure.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/firebase_registration_providers.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Hàng đang có con trỏ. Không tự chuyển khi hàng trên đủ số.
enum AuthInputRow { phone, pin, confirm }

/// Trạng thái form màn đăng ký mới: SĐT (numpad) + PIN×2 (numpad).
final class AuthRegisterFormState {
  const AuthRegisterFormState({
    this.digits = '',
    this.pin = '',
    this.pinConfirm = '',
    this.status = const LoginInitial(),
    this.row = AuthInputRow.phone,
    this.overflow = false,
  });

  final String digits;
  final String pin;
  final String pinConfirm;
  final LoginStatus status;
  final AuthInputRow row;

  /// Gõ thêm khi hàng đang chọn đã đủ số.
  final bool overflow;

  String? get phone => PhoneValidator.normalize(digits);
  bool get isPhoneValid => phone != null;
  bool get showPhoneError => PhoneValidator.hasFormatError(digits);

  bool get pinFull => pin.length == PinPolicy.length;
  bool get pinWeak => pinFull && PinPolicy.isWeak(pin);

  bool get confirmFull => pinConfirm.length == PinPolicy.length;
  bool get pinMismatch => confirmFull && pinConfirm != pin;

  bool get isSending => status is LoginSending;

  AuthFailure? get failure {
    final s = status;
    return s is LoginFailure ? s.failure : null;
  }

  /// Đủ điều kiện gửi: SĐT hợp lệ, 2 PIN đúng và khớp.
  bool get canSubmit =>
      isPhoneValid &&
      pinFull &&
      !pinWeak &&
      confirmFull &&
      !pinMismatch &&
      !isSending;

  AuthRegisterFormState copyWith({
    String? digits,
    String? pin,
    String? pinConfirm,
    LoginStatus? status,
    AuthInputRow? row,
    bool? overflow,
  }) => AuthRegisterFormState(
    digits: digits ?? this.digits,
    pin: pin ?? this.pin,
    pinConfirm: pinConfirm ?? this.pinConfirm,
    status: status ?? this.status,
    row: row ?? this.row,
    overflow: overflow ?? this.overflow,
  );

  @override
  String toString() => 'AuthRegisterFormState(***)';
}

/// Không autoDispose: bấm "Đổi số" từ màn mã quay về đây thì SĐT + PIN
/// đã gõ vẫn còn nguyên (OtpPage dùng `context.go`, màn cũ bị hủy).
final authRegisterControllerProvider =
    NotifierProvider<AuthRegisterController, AuthRegisterFormState>(
      AuthRegisterController.new,
      name: 'authRegisterController',
    );

/// Controller màn đăng ký: SĐT (numpad) → PIN×2 (numpad) → OTP.
///
/// Luồng: nhập SĐT + 2 PIN → submit → requestOtp(purpose: register)
/// → route sang OtpPage → sau OTP thành công → LoginAwaitingInfo
/// → route sang RegisterInfoPage để nhập tên/quán/ngành.
class AuthRegisterController extends Notifier<AuthRegisterFormState> {
  @override
  AuthRegisterFormState build() => const AuthRegisterFormState();

  // ── Con trỏ ──────────────────────────────────────────────────────────────

  void focusPhone() =>
      state = state.copyWith(row: AuthInputRow.phone, overflow: false);

  void focusPin() =>
      state = state.copyWith(row: AuthInputRow.pin, overflow: false);

  void focusConfirm() =>
      state = state.copyWith(row: AuthInputRow.confirm, overflow: false);

  void addDigit(String d) {
    if (state.isSending) return;
    switch (state.row) {
      case AuthInputRow.phone:
        if (state.digits.length >= PhoneValidator.length) {
          state = state.copyWith(overflow: true);
          return;
        }
        state = AuthRegisterFormState(digits: state.digits + d);
      case AuthInputRow.pin:
        if (state.pin.length >= PinPolicy.length) {
          state = state.copyWith(overflow: true);
          return;
        }
        state = state.copyWith(
          pin: state.pin + d,
          pinConfirm: '',
          overflow: false,
          status: const LoginInitial(),
        );
      case AuthInputRow.confirm:
        if (state.pinConfirm.length >= PinPolicy.length) {
          state = state.copyWith(overflow: true);
          return;
        }
        state = state.copyWith(
          pinConfirm: state.pinConfirm + d,
          overflow: false,
          status: const LoginInitial(),
        );
    }
  }

  void backspace() {
    if (state.isSending) return;
    if (state.overflow) {
      state = state.copyWith(overflow: false);
      return;
    }
    switch (state.row) {
      case AuthInputRow.phone:
        if (state.digits.isEmpty) return;
        state = AuthRegisterFormState(
          digits: state.digits.substring(0, state.digits.length - 1),
        );
      case AuthInputRow.pin:
        if (state.pin.isEmpty) return;
        state = state.copyWith(
          pin: state.pin.substring(0, state.pin.length - 1),
          pinConfirm: '',
          status: const LoginInitial(),
        );
      case AuthInputRow.confirm:
        if (state.pinConfirm.isEmpty) return;
        state = state.copyWith(
          pinConfirm: state.pinConfirm.substring(
            0,
            state.pinConfirm.length - 1,
          ),
          status: const LoginInitial(),
        );
    }
  }

  void clearPhone() {
    if (state.isSending) return;
    state = const AuthRegisterFormState();
  }

  // ── Gửi ──────────────────────────────────────────────────────────────────

  Future<void> submit() async {
    final phone = state.phone;
    if (phone == null || !state.canSubmit) return;
    if (!ref.read(loginOnlineProvider)) return;

    final pin = state.pin;
    final draft = RegisterDraft(
      fullName: '',
      acceptedTermsAt: ref.read(clockProvider).nowUtc(),
      pin: pin,
    );

    state = state.copyWith(status: const LoginSending());
    try {
      if (ref.read(firebaseRegistrationEnabledProvider)) {
        ref.read(registerPendingProvider.notifier).set(null);
        ref.read(loginChallengeProvider.notifier).set(null);
        final attempt = await runRegistration(() {
          final coordinator = ref.read(registrationCoordinatorProvider)!;
          coordinator.discard();
          return coordinator.start(phone: phone);
        }, ref.read(clockProvider).nowUtc());
        if (!ref.mounted) return;
        final challenge = LoginChallenge.fromFirebase(
          attempt,
          ref.read(clockProvider).nowUtc(),
          draft: draft,
        );
        ref.read(loginChallengeProvider.notifier).set(challenge);
        state = state.copyWith(status: LoginCodeSent(challenge));
        return;
      }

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
    state = state.copyWith(status: LoginFailure(failure));
  }
}
