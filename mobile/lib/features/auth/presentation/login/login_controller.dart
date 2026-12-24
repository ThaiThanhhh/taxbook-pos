import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Trạng thái form màn đăng nhập: SĐT (numpad) + PIN 6 số (1 lần).
final class LoginFormState {
  const LoginFormState({
    this.digits = '',
    this.pin = '',
    this.status = const LoginInitial(),
    this.pinError,
    this.phoneFocused = true,
    this.phoneOverflow = false,
    this.pinOverflow = false,
  });

  final String digits;
  final String pin;
  final LoginStatus status;

  /// Lỗi PIN cục bộ: sai PIN đã lưu hoặc PIN yếu.
  final AuthFailure? pinError;

  /// `true` = con trỏ đang ở ô SĐT. Không tự nhảy sang PIN khi đủ 10 số.
  final bool phoneFocused;
  final bool phoneOverflow;
  final bool pinOverflow;

  String? get phone => PhoneValidator.normalize(digits);
  bool get isPhoneValid => phone != null;
  bool get showPhoneError => PhoneValidator.hasFormatError(digits);

  bool get isPinFull => pin.length == PinPolicy.length;
  bool get isSending => status is LoginSending;

  /// Đủ điều kiện gửi: SĐT hợp lệ, PIN đủ 6 số, không đang gửi.
  bool get canSubmit => isPhoneValid && isPinFull && !isSending;

  LoginFormState copyWith({
    String? digits,
    String? pin,
    LoginStatus? status,
    AuthFailure? pinError,
    bool clearPinError = false,
    bool? phoneFocused,
    bool? phoneOverflow,
    bool? pinOverflow,
  }) => LoginFormState(
    digits: digits ?? this.digits,
    pin: pin ?? this.pin,
    status: status ?? this.status,
    pinError: clearPinError ? null : (pinError ?? this.pinError),
    phoneFocused: phoneFocused ?? this.phoneFocused,
    phoneOverflow: phoneOverflow ?? this.phoneOverflow,
    pinOverflow: pinOverflow ?? this.pinOverflow,
  );

  @override
  String toString() => 'LoginFormState(***)';
}

final loginControllerProvider =
    NotifierProvider.autoDispose<LoginController, LoginFormState>(
      LoginController.new,
      name: 'loginController',
    );

/// Controller màn đăng nhập mới: SĐT (numpad) → PIN (numpad) → OTP.
///
/// PIN được kiểm CỤC BỘ trước khi gửi OTP:
/// - Nếu thiết bị đã có hash → kiểm khớp; sai thì báo lỗi, không gửi mã.
/// - Nếu chưa có hash (thiết bị mới) → bỏ qua kiểm, lưu hash sau khi OTP xong.
class LoginController extends Notifier<LoginFormState> {
  @override
  LoginFormState build() => const LoginFormState();

  // ── SĐT (phase 1) ────────────────────────────────────────────────────────

  void addPhoneDigit(String d) {
    if (state.isSending || !state.phoneFocused) return;
    if (state.digits.length >= PhoneValidator.length) {
      state = state.copyWith(phoneOverflow: true);
      return;
    }
    state = LoginFormState(digits: state.digits + d);
  }

  void backspacePhone() {
    final s = state.digits;
    if (state.isSending || !state.phoneFocused || s.isEmpty) {
      if (state.phoneOverflow) state = state.copyWith(phoneOverflow: false);
      return;
    }
    state = LoginFormState(digits: s.substring(0, s.length - 1));
  }

  void focusPhone() => state = state.copyWith(
    phoneFocused: true,
    phoneOverflow: false,
    pinOverflow: false,
  );

  void focusPin() => state = state.copyWith(
    phoneFocused: false,
    phoneOverflow: false,
    pinOverflow: false,
  );

  // ── PIN (phase 2) ────────────────────────────────────────────────────────

  void addPinDigit(String d) {
    if (state.isSending || state.phoneFocused) return;
    if (state.pin.length >= PinPolicy.length) {
      state = state.copyWith(pinOverflow: true);
      return;
    }
    state = state.copyWith(
      pin: state.pin + d,
      clearPinError: true,
      pinOverflow: false,
    );
  }

  void backspacePin() {
    if (state.isSending || state.phoneFocused) return;
    if (state.pinOverflow && state.pin.length == PinPolicy.length) {
      state = state.copyWith(pinOverflow: false);
      return;
    }
    final p = state.pin;
    if (p.isEmpty) return;
    state = state.copyWith(
      pin: p.substring(0, p.length - 1),
      clearPinError: true,
      pinOverflow: false,
    );
  }

  void clearPhone() {
    if (state.isSending) return;
    state = const LoginFormState();
  }

  // ── Gửi ──────────────────────────────────────────────────────────────────

  Future<void> submit() async {
    final phone = state.phone;
    if (phone == null || !state.isPinFull || state.isSending) return;
    if (!ref.read(loginOnlineProvider)) return;

    final pin = state.pin;

    // Kiểm PIN cục bộ nếu thiết bị đã lưu hash.
    final stored = await ref.read(localPinStoreProvider).readHash(phone);
    if (!ref.mounted) return;
    if (stored != null && !PinHasher.matches(pin, stored)) {
      _rejectCredentials();
      return;
    }

    // Kiểm với nguồn tài khoản: số chưa đăng ký hoặc PIN sai → ở lại màn này,
    // KHÔNG xin mã, KHÔNG sang đăng ký. Hai lỗi dùng chung một câu.
    state = state.copyWith(status: const LoginSending());
    try {
      await ref.read(checkLoginProvider)(phone: phone, pin: pin);
    } on PhoneNotFound {
      if (!ref.mounted) return;
      _rejectCredentials();
      return;
    } on PinInvalid {
      if (!ref.mounted) return;
      _rejectCredentials();
      return;
    } on AuthFailure catch (failure) {
      _fail(failure);
      return;
    } on Exception {
      _fail(const Unknown());
      return;
    }
    if (!ref.mounted) return;

    // Lưu draft để OtpController dùng sau khi verify thành công.
    ref
        .read(loginDraftProvider.notifier)
        .set(LoginDraft(phone: phone, pin: pin));

    try {
      final response = await ref.read(requestOtpProvider)(phone);
      if (!ref.mounted) return;
      final challenge = LoginChallenge.fromResponse(
        phone,
        response,
        ref.read(clockProvider).nowUtc(),
      );
      ref.read(loginChallengeProvider.notifier).set(challenge);
      state = state.copyWith(status: LoginCodeSent(challenge));
    } on PhoneNotFound {
      // Máy chủ thật từ chối số chưa đăng ký ngay ở bước xin mã.
      if (!ref.mounted) return;
      ref.read(loginDraftProvider.notifier).set(null);
      _rejectCredentials();
    } on AuthFailure catch (failure) {
      _fail(failure);
    } on Exception {
      _fail(const Unknown());
    }
  }

  /// Không tiết lộ số nào đã đăng ký: "chưa có tài khoản" và "sai PIN" cùng
  /// một lỗi. Trả về trạng thái nhập (không còn đang gửi) để người dùng sửa.
  void _rejectCredentials() {
    state = state.copyWith(
      status: const LoginInitial(),
      pinError: const PinInvalid(attemptsLeft: 0),
    );
    ref.read(errorHapticProvider)();
  }

  void _fail(AuthFailure failure) {
    if (!ref.mounted) return;
    state = state.copyWith(status: LoginFailure(failure));
  }
}
