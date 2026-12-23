import 'dart:async';

import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ba màn của M-10e: giới thiệu + gửi mã → nhập mã → đặt PIN mới.
enum ForgotPinStep { info, otp, pin }

/// Trạng thái M-10e. [pin] / [pinConfirm] chỉ ở RAM, không có `toString`,
/// không bao giờ được log; bị xóa khi quay lại, khi mã sai và khi xong.
final class ForgotPinState {
  const ForgotPinState({
    required this.phone,
    this.step = ForgotPinStep.info,
    this.code = '',
    this.pin = '',
    this.pinConfirm = '',
    this.busy = false,
    this.failure,
    this.flashing = false,
    this.errorVersion = 0,
    this.resendAt,
    this.done = false,
    this.confirming = false,
    this.overflow = false,
  });

  /// Số đầy đủ (chỉ ở RAM); hiển thị qua [phoneMasked].
  final String phone;
  final ForgotPinStep step;
  final String code;
  final String pin;
  final String pinConfirm;
  final bool busy;
  final AuthFailure? failure;

  /// Mã sai: 6 ô đỏ ~600 ms rồi tự xóa.
  final bool flashing;
  final int errorVersion;

  /// UTC. Trước mốc này chưa được gửi lại mã.
  final DateTime? resendAt;

  /// Đặt PIN xong. Page lắng nghe để báo thành công rồi về đăng nhập.
  final bool done;

  /// Con trỏ ở hàng nhập lại PIN. Không tự bật khi PIN lần 1 đủ 6 số.
  final bool confirming;
  final bool overflow;

  String get phoneMasked => phone.length < 7
      ? '****'
      : '${phone.substring(0, 3)}${'*' * (phone.length - 6)}'
            '${phone.substring(phone.length - 3)}';

  bool get codeLocked => failure is OtpLocked;
  bool get codeExpired => failure is OtpExpired;

  /// PIN mới đã đủ 6 số mà dễ đoán → chặn, chưa cho nhập lại.
  bool get pinWeak => pin.length == PinPolicy.length && PinPolicy.isWeak(pin);

  /// Nhập lại đủ 6 số nhưng khác lần đầu.
  bool get pinMismatch =>
      pinConfirm.length == PinPolicy.length && pinConfirm != pin;

  /// Có thể bấm ✓ ở màn đặt PIN.
  bool get pinReady =>
      pin.length == PinPolicy.length &&
      !pinWeak &&
      pinConfirm.length == PinPolicy.length &&
      !pinMismatch;

  ForgotPinState copyWith({
    ForgotPinStep? step,
    String? code,
    String? pin,
    String? pinConfirm,
    bool? busy,
    AuthFailure? failure,
    bool clearFailure = false,
    bool? flashing,
    int? errorVersion,
    DateTime? resendAt,
    bool? done,
    bool? confirming,
    bool? overflow,
  }) => ForgotPinState(
    phone: phone,
    step: step ?? this.step,
    code: code ?? this.code,
    pin: pin ?? this.pin,
    pinConfirm: pinConfirm ?? this.pinConfirm,
    busy: busy ?? this.busy,
    failure: clearFailure ? null : (failure ?? this.failure),
    flashing: flashing ?? this.flashing,
    errorVersion: errorVersion ?? this.errorVersion,
    resendAt: resendAt ?? this.resendAt,
    done: done ?? this.done,
    confirming: confirming ?? this.confirming,
    overflow: overflow ?? this.overflow,
  );

  @override
  String toString() => 'ForgotPinState(${step.name})';
}

/// Theo từng số điện thoại; tự hủy khi rời màn (PIN trong RAM biến mất).
final forgotPinControllerProvider = NotifierProvider.autoDispose
    .family<ForgotPinController, ForgotPinState, String>(
      ForgotPinController.new,
      name: 'forgotPin',
    );

class ForgotPinController extends Notifier<ForgotPinState> {
  ForgotPinController(this.phone);

  final String phone;

  /// Thời gian 6 ô hiện đỏ trước khi tự xóa.
  static const Duration flashDuration = Duration(milliseconds: 600);

  Timer? _flashTimer;

  @override
  ForgotPinState build() {
    ref.onDispose(() => _flashTimer?.cancel());
    return ForgotPinState(phone: phone);
  }

  DateTime get _now => ref.read(clockProvider).nowUtc();
  bool get _online => ref.read(loginOnlineProvider);

  /// Bước 1 → 2: xin mã. Mất mạng giữa chừng: báo lỗi, vẫn ở bước 1, bấm lại
  /// là thử lại.
  Future<void> sendCode() => _requestCode(next: ForgotPinStep.otp);

  /// Gửi lại mã (ở bước 2). Xóa mã đang gõ.
  Future<void> resend() => _requestCode(next: ForgotPinStep.otp);

  Future<void> _requestCode({required ForgotPinStep next}) async {
    if (state.busy || !_online) return;
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      final r = await ref.read(resetPinProvider).request(phone);
      if (!ref.mounted) return;
      state = state.copyWith(
        busy: false,
        step: next,
        code: '',
        resendAt: _now.add(r.resendAfter),
      );
    } on AuthFailure catch (f) {
      _fail(f);
    } on Exception {
      _fail(const Unknown());
    }
  }

  void focusPin() {
    if (state.busy) return;
    state = state.copyWith(confirming: false, overflow: false);
  }

  void focusConfirm() {
    if (state.busy) return;
    if (state.pin.length < PinPolicy.length || state.pinWeak) return;
    state = state.copyWith(confirming: true, overflow: false);
  }

  void addDigit(String d) {
    if (state.busy || state.flashing) return;
    switch (state.step) {
      case ForgotPinStep.info:
        return;
      case ForgotPinStep.otp:
        if (state.codeLocked || state.codeExpired) return;
        if (state.code.length >= 6) {
          state = state.copyWith(overflow: true);
          return;
        }
        final next = state.code + d;
        state = state.copyWith(code: next, clearFailure: true, overflow: false);
        // 6 số → tự chuyển sang bước đặt PIN ngay (không cần bấm →).
        if (next.length == 6) submitCode();
      case ForgotPinStep.pin:
        if (!state.confirming) {
          if (state.pin.length >= PinPolicy.length) {
            state = state.copyWith(overflow: true);
            return;
          }
          state = state.copyWith(
            pin: state.pin + d,
            clearFailure: true,
            overflow: false,
          );
        } else if (!state.pinWeak) {
          if (state.pinConfirm.length >= PinPolicy.length) {
            state = state.copyWith(overflow: true);
            return;
          }
          final next = state.pinConfirm + d;
          state = state.copyWith(
            pinConfirm: next,
            clearFailure: true,
            overflow: false,
          );
          if (next.length == PinPolicy.length) unawaited(submitPin());
        }
    }
  }

  void backspace() {
    if (state.busy || state.flashing) return;
    if (state.overflow) {
      state = state.copyWith(overflow: false);
      return;
    }
    switch (state.step) {
      case ForgotPinStep.info:
        return;
      case ForgotPinStep.otp:
        final c = state.code;
        if (c.isEmpty) return;
        state = state.copyWith(
          code: c.substring(0, c.length - 1),
          clearFailure: true,
        );
      case ForgotPinStep.pin:
        if (state.confirming) {
          if (state.pinConfirm.isEmpty) return;
          state = state.copyWith(
            pinConfirm: state.pinConfirm.substring(
              0,
              state.pinConfirm.length - 1,
            ),
          );
          return;
        }
        if (state.pin.isEmpty) return;
        state = state.copyWith(
          pin: state.pin.substring(0, state.pin.length - 1),
          clearFailure: true,
        );
    }
  }

  /// Bước 2 → 3. Hợp đồng gộp mã và PIN mới vào MỘT lần gọi, nên mã chỉ
  /// được máy chủ kiểm ở bước cuối; mã sai thì quay lại đây.
  void submitCode() {
    if (state.step != ForgotPinStep.otp || state.busy) return;
    if (state.code.length != 6 || state.codeLocked || state.codeExpired) return;
    state = state.copyWith(step: ForgotPinStep.pin, clearFailure: true);
  }

  /// Bước 3: gửi mã + PIN mới. Giữ nguyên mọi thứ đã nhập nếu lỗi mạng.
  Future<void> submitPin() async {
    if (state.step != ForgotPinStep.pin || state.busy) return;
    if (!state.pinReady || !_online) return;
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      final session = await ref
          .read(resetPinProvider)
          .confirm(phone: phone, otp: state.code, newPin: state.pin);
      if (!ref.mounted) return;
      // Lưu phiên mới và PIN băm vào kho thiết bị.
      await ref.read(sessionStoreProvider).save(session);
      if (!ref.mounted) return;
      await ref
          .read(localPinStoreProvider)
          .saveHash(phone, PinHasher.hash(state.pin));
      if (!ref.mounted) return;
      // Kích hoạt phiên → router tự đưa vào trang chủ, không cần pop/go.
      ref
          .read(authControllerProvider.notifier)
          .activate(session, pinVerified: true);
      // Xóa PIN khỏi RAM ngay khi xong.
      state = state.copyWith(
        busy: false,
        pin: '',
        pinConfirm: '',
        code: '',
        done: true,
      );
    } on AuthFailure catch (f) {
      _failConfirm(f);
    } on Exception {
      _failConfirm(const Unknown());
    }
  }

  /// ← : lùi một bước (giữ mã đã gõ). Trả `false` khi đang ở bước đầu (page
  /// tự rời màn).
  bool back() {
    if (state.busy) return true;
    switch (state.step) {
      case ForgotPinStep.info:
        return false;
      case ForgotPinStep.otp:
        state = state.copyWith(
          step: ForgotPinStep.info,
          code: '',
          clearFailure: true,
        );
      case ForgotPinStep.pin:
        state = state.copyWith(
          step: ForgotPinStep.otp,
          pin: '',
          pinConfirm: '',
          clearFailure: true,
        );
    }
    return true;
  }

  /// Hết giờ khóa nhập mã.
  void unlockElapsed() {
    if (!ref.mounted || !state.codeLocked) return;
    state = state.copyWith(code: '', clearFailure: true);
  }

  void _fail(AuthFailure f) {
    if (!ref.mounted) return;
    state = state.copyWith(busy: false, failure: f);
  }

  void _failConfirm(AuthFailure f) {
    if (!ref.mounted) return;
    switch (f) {
      case OtpInvalid() || OtpExpired() || OtpLocked():
        // Mã sai / hết hạn / bị khóa → quay lại màn nhập mã, bỏ PIN đã gõ.
        final wrong = f is OtpInvalid;
        state = state.copyWith(
          busy: false,
          step: ForgotPinStep.otp,
          pin: '',
          pinConfirm: '',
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
      case PinWeak():
        state = state.copyWith(
          busy: false,
          pin: '',
          pinConfirm: '',
          failure: f,
        );
      default:
        // Mất mạng, quá nhanh, lỗi lạ: giữ nguyên mọi thứ để bấm ✓ thử lại.
        state = state.copyWith(busy: false, failure: f);
    }
  }
}
