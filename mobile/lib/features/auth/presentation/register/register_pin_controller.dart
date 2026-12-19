import 'dart:async';

import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Trạng thái M-04 · Đặt mã PIN khi đăng ký. [pin] / [pinConfirm] chỉ ở RAM,
/// không có `toString`, không được log; bị xóa khi xong hoặc khi PIN yếu.
final class RegisterPinState {
  const RegisterPinState({
    this.pin = '',
    this.pinConfirm = '',
    this.busy = false,
    this.failure,
    this.confirming = false,
    this.overflow = false,
  });

  final String pin;
  final String pinConfirm;
  final bool busy;
  final AuthFailure? failure;

  /// `true` = con trỏ ở hàng nhập lại. Không tự bật khi PIN lần 1 đủ 6 số.
  final bool confirming;
  final bool overflow;

  /// PIN đã đủ 6 số mà dễ đoán → chặn, chưa cho nhập lại.
  bool get pinWeak => pin.length == PinPolicy.length && PinPolicy.isWeak(pin);

  /// Nhập lại đủ 6 số nhưng khác lần đầu.
  bool get pinMismatch =>
      pinConfirm.length == PinPolicy.length && pinConfirm != pin;

  bool get ready =>
      pin.length == PinPolicy.length &&
      !pinWeak &&
      pinConfirm.length == PinPolicy.length &&
      !pinMismatch;

  RegisterPinState copyWith({
    String? pin,
    String? pinConfirm,
    bool? busy,
    AuthFailure? failure,
    bool clearFailure = false,
    bool? confirming,
    bool? overflow,
  }) => RegisterPinState(
    pin: pin ?? this.pin,
    pinConfirm: pinConfirm ?? this.pinConfirm,
    busy: busy ?? this.busy,
    failure: clearFailure ? null : (failure ?? this.failure),
    confirming: confirming ?? this.confirming,
    overflow: overflow ?? this.overflow,
  );

  @override
  String toString() => 'RegisterPinState(***)';
}

final registerPinControllerProvider =
    NotifierProvider.autoDispose<RegisterPinController, RegisterPinState>(
      RegisterPinController.new,
      name: 'registerPin',
    );

/// Bước 3/3 của đăng ký: PIN + nhập lại PIN → tạo tài khoản → mở phiên (router
/// tự đưa sang /onboarding vì chưa thiết lập hộ).
class RegisterPinController extends Notifier<RegisterPinState> {
  @override
  RegisterPinState build() => const RegisterPinState();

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
    if (state.busy) return;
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
      return;
    }
    if (state.pinWeak) return;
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
    if (state.ready) unawaited(submit());
  }

  void backspace() {
    if (state.busy) return;
    if (state.overflow) {
      state = state.copyWith(overflow: false);
      return;
    }
    if (state.confirming) {
      if (state.pinConfirm.isEmpty) return;
      state = state.copyWith(
        pinConfirm: state.pinConfirm.substring(0, state.pinConfirm.length - 1),
      );
      return;
    }
    if (state.pin.isEmpty) return;
    state = state.copyWith(
      pin: state.pin.substring(0, state.pin.length - 1),
      clearFailure: true,
    );
  }

  /// Tạo tài khoản bằng họ tên + PIN. Token xác nhận lấy từ RAM.
  Future<void> submit() async {
    if (state.busy || !state.ready) return;
    final pending = ref.read(registerPendingProvider);
    if (pending == null) {
      state = state.copyWith(failure: const SessionExpired());
      return;
    }
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      final session = await ref.read(registerProvider)(
        phone: pending.phone,
        fullName: pending.draft.fullName,
        taxCode: pending.draft.taxCode,
        acceptedTermsAt: pending.draft.acceptedTermsAt,
        verificationToken: pending.verificationToken,
        pin: state.pin,
      );
      if (!ref.mounted) return;
      // Lưu PIN băm vào kho thiết bị: lần sau mở app dùng màn gate.
      await ref
          .read(localPinStoreProvider)
          .saveHash(pending.phone, PinHasher.hash(state.pin));
      if (!ref.mounted) return;
      state = const RegisterPinState();
      ref.read(hapticProvider)();
      ref.read(registerPendingProvider.notifier).set(null);
      ref.read(loginChallengeProvider.notifier).set(null);
      ref.read(registerFormProvider.notifier).reset();
      // pinVerified = true: đã đặt PIN xong, không cần qua màn gate.
      ref
          .read(authControllerProvider.notifier)
          .activate(session, pinVerified: true);
    } on AuthFailure catch (f) {
      _fail(f);
    } on Exception {
      _fail(const Unknown());
    }
  }

  void _fail(AuthFailure f) {
    if (!ref.mounted) return;
    // PIN bị từ chối: xóa để đặt lại. Lỗi mạng: giữ nguyên để thử lại.
    state = f is PinWeak
        ? RegisterPinState(failure: f)
        : state.copyWith(busy: false, failure: f);
  }
}
