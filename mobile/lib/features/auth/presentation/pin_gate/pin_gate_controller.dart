import 'dart:async';

import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_gate.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Hai chế độ của màn PIN thiết bị:
/// - [verify]: mở app đã có phiên → nhập PIN để vào.
/// - [create]: lần đầu trên máy này (máy mới hoặc xóa PIN) → đặt PIN mới.
enum PinGateMode { verify, create }

final class PinGateState {
  const PinGateState({
    required this.phone,
    required this.mode,
    this.pin = '',
    this.pinConfirm = '',
    this.busy = false,
    this.failure,
    this.gate = PinGate.empty,
    this.flashing = false,
    this.errorVersion = 0,
    this.confirming = false,
    this.overflow = false,
  });

  final String phone;
  final PinGateMode mode;
  final String pin;

  /// Chỉ dùng ở chế độ [PinGateMode.create] — nhập lại để xác nhận.
  final String pinConfirm;
  final bool busy;
  final AuthFailure? failure;

  /// Đếm lần sai và mốc khóa (chế độ verify).
  final PinGate gate;

  /// Đang hiện đỏ trước khi tự xóa.
  final bool flashing;
  final int errorVersion;

  /// Hàng nhập lại đang có con trỏ. Không tự bật khi PIN lần 1 đủ 6 số.
  final bool confirming;
  final bool overflow;

  bool get pinWeak =>
      mode == PinGateMode.create &&
      pin.length == PinPolicy.length &&
      PinPolicy.isWeak(pin);

  bool get pinMismatch =>
      mode == PinGateMode.create &&
      pinConfirm.length == PinPolicy.length &&
      pinConfirm != pin;

  bool get createReady =>
      mode == PinGateMode.create &&
      pin.length == PinPolicy.length &&
      !pinWeak &&
      pinConfirm.length == PinPolicy.length &&
      !pinMismatch;

  bool get verifyReady =>
      mode == PinGateMode.verify && pin.length == PinPolicy.length;

  PinGateState copyWith({
    String? pin,
    String? pinConfirm,
    bool? busy,
    AuthFailure? failure,
    bool clearFailure = false,
    PinGate? gate,
    bool? flashing,
    int? errorVersion,
    bool? confirming,
    bool? overflow,
  }) => PinGateState(
    phone: phone,
    mode: mode,
    pin: pin ?? this.pin,
    pinConfirm: pinConfirm ?? this.pinConfirm,
    busy: busy ?? this.busy,
    failure: clearFailure ? null : (failure ?? this.failure),
    gate: gate ?? this.gate,
    flashing: flashing ?? this.flashing,
    errorVersion: errorVersion ?? this.errorVersion,
    confirming: confirming ?? this.confirming,
    overflow: overflow ?? this.overflow,
  );

  @override
  String toString() => 'PinGateState(${mode.name}, ***)';
}

/// Theo phone; autoDispose: PIN trong RAM mất khi rời màn.
final pinGateControllerProvider = NotifierProvider.autoDispose
    .family<PinGateController, PinGateState, String>(
      PinGateController.new,
      name: 'pinGate',
    );

class PinGateController extends Notifier<PinGateState> {
  PinGateController(this.phone);

  final String phone;

  static const Duration _flashDuration = Duration(milliseconds: 600);
  Timer? _flashTimer;

  @override
  PinGateState build() {
    ref.onDispose(() => _flashTimer?.cancel());
    return PinGateState(phone: phone, mode: _initialMode());
  }

  PinGateMode _initialMode() {
    // Nếu chưa có PIN băm cho số này → chế độ tạo PIN.
    // Kiểm bất đồng bộ, nhưng build() phải trả về đồng bộ.
    // Ta khởi đầu bằng verify rồi chuyển sau khi load xong.
    unawaited(_loadMode());
    return PinGateMode.verify;
  }

  Future<void> _loadMode() async {
    final stored = await ref.read(localPinStoreProvider).readHash(phone);
    if (!ref.mounted) return;
    if (stored == null || stored.isEmpty) {
      if (ref.read(fakeAuthActiveProvider)) {
        state = PinGateState(phone: phone, mode: PinGateMode.create);
      }
    } else {
      final g = await ref.read(pinGateStoreProvider).read(phone);
      if (!ref.mounted) return;
      state = state.copyWith(gate: g);
    }
  }

  DateTime get _now => ref.read(clockProvider).nowUtc();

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
    if (state.gate.isLocked(_now)) return;

    switch (state.mode) {
      case PinGateMode.verify:
        if (state.pin.length >= PinPolicy.length) {
          state = state.copyWith(overflow: true);
          return;
        }
        final next = state.pin + d;
        state = state.copyWith(pin: next, clearFailure: true, overflow: false);
        if (next.length == PinPolicy.length) unawaited(submit());

      case PinGateMode.create:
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
          if (state.createReady) unawaited(submit());
        }
    }
  }

  void backspace() {
    if (state.busy || state.flashing) return;
    if (state.overflow) {
      state = state.copyWith(overflow: false);
      return;
    }
    if (state.mode == PinGateMode.create && state.confirming) {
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

  Future<void> submit() async {
    if (state.busy) return;
    switch (state.mode) {
      case PinGateMode.verify:
        await _verify();
      case PinGateMode.create:
        await _create();
    }
  }

  Future<void> _verify() async {
    if (state.pin.length != PinPolicy.length) return;
    final auth = ref.read(authControllerProvider).value;
    final loginId = auth?.loginId;
    if (loginId == null || auth?.user?.phone != phone) return;
    state = state.copyWith(busy: true, clearFailure: true);
    final stored = await ref.read(localPinStoreProvider).readHash(phone);
    final gate = await ref.read(pinGateStoreProvider).read(phone);
    if (!ref.mounted) return;
    if (gate.isLocked(_now)) {
      state = state.copyWith(busy: false, pin: '', gate: gate);
      return;
    }

    if (stored == null || stored.isEmpty) {
      // Không tìm thấy PIN lưu → chuyển sang chế độ tạo PIN.
      state = state.copyWith(busy: false, pin: '', failure: const Unknown());
      return;
    }

    state = state.copyWith(gate: gate);
    // Thêm chút delay để bảo vệ timing attack khi sai PIN.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!ref.mounted) return;

    if (PinHasher.matches(state.pin, stored)) {
      // Đúng PIN → xóa đếm lượt sai, mở app.
      await ref.read(pinGateStoreProvider).save(phone, PinGate.empty);
      if (!ref.mounted) return;
      ref.read(hapticProvider)();
      ref.read(authControllerProvider.notifier).markLocalPinVerified(
        loginId: loginId,
        phone: phone,
      );
    } else {
      // Sai PIN: cập nhật đếm.
      final now = _now;
      var gate = state.gate;
      if (gate.isLocked(now)) {
        // Vẫn đang khóa (không nên xảy ra nếu UI đúng).
        state = state.copyWith(busy: false);
        return;
      }
      final newWrong = gate.wrong + 1;
      if (newWrong >= PinGatePolicy.maxWrong) {
        gate = PinGate(
          wrong: newWrong,
          lockedUntil: now.add(PinGatePolicy.lockDuration),
        );
      } else {
        gate = PinGate(wrong: newWrong);
      }
      await ref.read(pinGateStoreProvider).save(phone, gate);
      if (!ref.mounted) return;

      final locked = gate.isLocked(_now);
      state = state.copyWith(
        busy: false,
        pin: '',
        gate: gate,
        flashing: !locked,
        errorVersion: state.errorVersion + 1,
        failure: locked ? PinLocked(retryAt: gate.lockedUntil!) : null,
      );
      if (!locked) {
        _flashTimer?.cancel();
        _flashTimer = Timer(_flashDuration, () {
          if (!ref.mounted) return;
          state = state.copyWith(flashing: false);
        });
      }
    }
  }

  Future<void> _create() async {
    if (!state.createReady || !ref.read(fakeAuthActiveProvider)) return;
    final auth = ref.read(authControllerProvider).value;
    final loginId = auth?.loginId;
    if (loginId == null || auth?.user?.phone != phone) return;
    state = state.copyWith(busy: true, clearFailure: true);

    final hashed = PinHasher.hash(state.pin);
    await ref.read(localPinStoreProvider).saveHash(phone, hashed);
    if (!ref.mounted) return;

    // Xóa đếm lượt sai (nếu có từ trước).
    await ref.read(pinGateStoreProvider).save(phone, PinGate.empty);
    if (!ref.mounted) return;

    ref.read(hapticProvider)();
    ref.read(authControllerProvider.notifier).markLocalPinVerified(
      loginId: loginId,
      phone: phone,
    );
  }

  /// Hết thời gian khóa: cho nhập lại.
  void lockExpired() {
    if (!ref.mounted || !state.gate.isLocked(_now)) return;
    state = state.copyWith(gate: PinGate.empty, clearFailure: true);
  }
}
