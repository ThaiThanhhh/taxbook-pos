import 'dart:async';

import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// M-10f: bước 1 (xác minh số cũ) đã xong nhờ phiên đăng nhập + PIN, nên màn
/// có hai bước thấy được: nhập số mới, rồi nhập mã gửi tới số mới.
enum PhoneChangeStep { form, otp }

/// Trạng thái M-10f. [currentPin] chỉ ở RAM, không có `toString`, bị xóa
/// ngay sau khi gửi (thành công hay sai PIN).
final class PhoneChangeState {
  const PhoneChangeState({
    required this.currentPhone,
    this.newPhone = '',
    this.newPhoneConfirm = '',
    this.currentPin = '',
    this.step = PhoneChangeStep.form,
    this.code = '',
    this.busy = false,
    this.failure,
    this.flashing = false,
    this.errorVersion = 0,
    this.resendAt,
    this.phoneTouched = false,
    this.confirmTouched = false,
    this.done = false,
  });

  /// Số đang đăng nhập (đã xác minh).
  final String currentPhone;
  final String newPhone;
  final String newPhoneConfirm;
  final String currentPin;
  final PhoneChangeStep step;
  final String code;
  final bool busy;
  final AuthFailure? failure;
  final bool flashing;
  final int errorVersion;
  final DateTime? resendAt;
  final bool phoneTouched;
  final bool confirmTouched;

  /// Đổi xong, phiên mới đã lưu.
  final bool done;

  static String _key(String s) =>
      PhoneValidator.normalize(s) ?? s.replaceAll(RegExp(r'[\s.]'), '');

  String? get _normalized => PhoneValidator.normalize(newPhone);

  /// Số mới trùng số đang dùng.
  bool get sameAsCurrent => _normalized != null && _normalized == currentPhone;

  /// Lỗi dưới ô "Số điện thoại mới". Số trùng số cũ báo ngay.
  String? get newPhoneError {
    if (failure is PhoneExists) return 'Số này đã có tài khoản khác';
    if (sameAsCurrent) return 'Số mới phải khác số hiện tại';
    if (newPhone.isEmpty) return null;
    final raw = newPhone.replaceAll(RegExp(r'[\s.]'), '');
    final early = !raw.startsWith('+') && PhoneValidator.hasFormatError(raw);
    if ((phoneTouched || early) && _normalized == null) {
      return PhoneValidator.errorMessage;
    }
    return null;
  }

  String? get confirmError {
    if (newPhoneConfirm.isEmpty) return null;
    return _key(newPhoneConfirm) == _key(newPhone)
        ? null
        : 'Số nhập lại chưa khớp';
  }

  /// Lỗi dưới ô PIN: chỉ khi sai PIN. Khóa có khối riêng với đếm ngược.
  String? get pinError => failure is PinInvalid
      ? 'Mã PIN chưa đúng. Bạn còn ${(failure! as PinInvalid).attemptsLeft} '
            'lần thử.'
      : null;

  bool get pinLocked => failure is PinLocked;

  bool get isValid =>
      _normalized != null &&
      !sameAsCurrent &&
      newPhoneConfirm.isNotEmpty &&
      _key(newPhoneConfirm) == _key(newPhone) &&
      currentPin.length == PinPolicy.length;

  bool get codeLocked => failure is OtpLocked;
  bool get codeExpired => failure is OtpExpired;

  String get newPhoneMasked {
    final p = _normalized ?? '';
    return p.length < 7
        ? '****'
        : '${p.substring(0, 3)}${'*' * (p.length - 6)}'
              '${p.substring(p.length - 3)}';
  }

  PhoneChangeState copyWith({
    String? newPhone,
    String? newPhoneConfirm,
    String? currentPin,
    PhoneChangeStep? step,
    String? code,
    bool? busy,
    AuthFailure? failure,
    bool clearFailure = false,
    bool? flashing,
    int? errorVersion,
    DateTime? resendAt,
    bool? phoneTouched,
    bool? confirmTouched,
    bool? done,
  }) => PhoneChangeState(
    currentPhone: currentPhone,
    newPhone: newPhone ?? this.newPhone,
    newPhoneConfirm: newPhoneConfirm ?? this.newPhoneConfirm,
    currentPin: currentPin ?? this.currentPin,
    step: step ?? this.step,
    code: code ?? this.code,
    busy: busy ?? this.busy,
    failure: clearFailure ? null : (failure ?? this.failure),
    flashing: flashing ?? this.flashing,
    errorVersion: errorVersion ?? this.errorVersion,
    resendAt: resendAt ?? this.resendAt,
    phoneTouched: phoneTouched ?? this.phoneTouched,
    confirmTouched: confirmTouched ?? this.confirmTouched,
    done: done ?? this.done,
  );

  @override
  String toString() => 'PhoneChangeState(${step.name})';
}

final phoneChangeControllerProvider =
    NotifierProvider.autoDispose<PhoneChangeController, PhoneChangeState>(
      PhoneChangeController.new,
      name: 'phoneChange',
    );

class PhoneChangeController extends Notifier<PhoneChangeState> {
  /// Thời gian 6 ô hiện đỏ trước khi tự xóa.
  static const Duration flashDuration = Duration(milliseconds: 600);

  Timer? _flashTimer;

  @override
  PhoneChangeState build() {
    ref.onDispose(() => _flashTimer?.cancel());
    final phone = ref.read(authControllerProvider).value?.user?.phone ?? '';
    return PhoneChangeState(currentPhone: phone);
  }

  DateTime get _now => ref.read(clockProvider).nowUtc();
  bool get _online => ref.read(loginOnlineProvider);

  // Sửa ô nào thì lỗi cũ không còn đúng; riêng khóa PIN thì giữ tới hết giờ.
  PhoneChangeState _edited(PhoneChangeState s) =>
      state.pinLocked ? s : s.copyWith(clearFailure: true);

  void setNewPhone(String v) => state = _edited(state.copyWith(newPhone: v));
  void setNewPhoneConfirm(String v) =>
      state = _edited(state.copyWith(newPhoneConfirm: v));
  void setCurrentPin(String v) =>
      state = _edited(state.copyWith(currentPin: v));
  void touchPhone() => state = state.copyWith(phoneTouched: true);
  void touchConfirm() => state = state.copyWith(confirmTouched: true);

  /// Kiểm PIN hiện tại rồi gửi mã tới số mới. Sai PIN: giảm lượt, xóa PIN.
  Future<void> submitForm() async {
    if (state.step != PhoneChangeStep.form || state.busy) return;
    if (!state.isValid || state.pinLocked || !_online) return;
    final phone = PhoneValidator.normalize(state.newPhone)!;
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      final r = await ref
          .read(changePhoneProvider)
          .request(newPhone: phone, currentPin: state.currentPin);
      if (!ref.mounted) return;
      state = state.copyWith(
        busy: false,
        currentPin: '',
        step: PhoneChangeStep.otp,
        code: '',
        resendAt: _now.add(r.resendAfter),
      );
    } on AuthFailure catch (f) {
      _failForm(f);
    } on Exception {
      _failForm(const Unknown());
    }
  }

  void addDigit(String d) {
    if (state.step != PhoneChangeStep.otp) return;
    if (state.busy || state.flashing) return;
    if (state.codeLocked || state.codeExpired || state.code.length >= 6) return;
    final next = state.code + d;
    state = state.copyWith(code: next, clearFailure: true);
    if (next.length == 6) unawaited(submitCode());
  }

  void backspace() {
    if (state.step != PhoneChangeStep.otp) return;
    if (state.busy || state.flashing || state.code.isEmpty) return;
    state = state.copyWith(
      code: state.code.substring(0, state.code.length - 1),
      clearFailure: true,
    );
  }

  /// Gửi mã tới máy chủ. Cờ `busy` đặt TRƯỚC mọi `await`, nên tự gửi và phím
  /// ✓ không bao giờ gọi trùng.
  Future<void> submitCode() async {
    if (state.step != PhoneChangeStep.otp || state.busy) return;
    if (state.code.length != 6 || state.codeLocked || state.codeExpired) return;
    if (!_online) return;
    final phone = PhoneValidator.normalize(state.newPhone)!;
    state = state.copyWith(busy: true);
    try {
      final session = await ref
          .read(changePhoneProvider)
          .confirm(newPhone: phone, otp: state.code);
      if (!ref.mounted) return;
      // Phiên mới đã được lưu. Báo cho app: người dùng giờ mang số mới.
      ref.read(authControllerProvider.notifier).activate(session);
      state = state.copyWith(busy: false, code: '', done: true);
    } on AuthFailure catch (f) {
      _failCode(f);
    } on Exception {
      _failCode(const Unknown());
    }
  }

  /// "Gửi lại mã": máy chủ cần PIN mỗi lần xin mã, mà app không giữ PIN, nên
  /// quay về form (số mới giữ nguyên, PIN để trống).
  void backToForm() {
    if (state.busy) return;
    state = state.copyWith(
      step: PhoneChangeStep.form,
      code: '',
      currentPin: '',
      flashing: false,
      clearFailure: true,
    );
  }

  /// Hết giờ khóa (PIN hoặc mã).
  void unlockElapsed() {
    if (!ref.mounted) return;
    if (state.pinLocked || state.codeLocked) {
      state = state.copyWith(code: '', clearFailure: true);
    }
  }

  void _failForm(AuthFailure f) {
    if (!ref.mounted) return;
    // Sai / khóa PIN: không giữ PIN đã gõ.
    final clearPin = f is PinInvalid || f is PinLocked;
    state = state.copyWith(
      busy: false,
      failure: f,
      currentPin: clearPin ? '' : null,
    );
  }

  void _failCode(AuthFailure f) {
    if (!ref.mounted) return;
    if (f is PhoneExists) {
      // Có người vừa lấy số này: về form để chọn số khác.
      state = state.copyWith(
        busy: false,
        step: PhoneChangeStep.form,
        code: '',
        currentPin: '',
        failure: f,
      );
      return;
    }
    final wrong = f is OtpInvalid;
    state = state.copyWith(
      busy: false,
      failure: f,
      flashing: wrong,
      errorVersion: wrong ? state.errorVersion + 1 : state.errorVersion,
    );
    if (wrong) {
      _flashTimer?.cancel();
      _flashTimer = Timer(flashDuration, () {
        if (!ref.mounted) return;
        state = state.copyWith(flashing: false, code: '');
      });
    }
    // Lỗi khác (mất mạng…): giữ mã đã gõ, bấm ✓ để thử lại.
  }
}
