import 'dart:async';

import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ba bước đổi PIN: PIN hiện tại → PIN mới → nhập lại PIN mới.
enum PinChangeStage { current, fresh, confirm }

/// Trạng thái màn Đổi mã PIN. Cả ba PIN chỉ ở RAM, không có `toString`,
/// bị xóa khi xong hoặc khi máy chủ từ chối.
final class PinChangeState {
  const PinChangeState({
    this.stage = PinChangeStage.current,
    this.current = '',
    this.fresh = '',
    this.confirm = '',
    this.busy = false,
    this.failure,
    this.done = false,
  });

  final PinChangeStage stage;
  final String current;
  final String fresh;
  final String confirm;
  final bool busy;
  final AuthFailure? failure;
  final bool done;

  /// PIN mới đủ 6 số mà dễ đoán → chặn.
  bool get freshWeak =>
      fresh.length == PinPolicy.length && PinPolicy.isWeak(fresh);

  bool get mismatch => confirm.length == PinPolicy.length && confirm != fresh;

  /// PIN mới trùng PIN cũ.
  bool get sameAsCurrent =>
      fresh.length == PinPolicy.length && fresh == current;

  /// Giá trị đang gõ ở bước hiện tại.
  String get active => switch (stage) {
    PinChangeStage.current => current,
    PinChangeStage.fresh => fresh,
    PinChangeStage.confirm => confirm,
  };

  PinChangeState copyWith({
    PinChangeStage? stage,
    String? current,
    String? fresh,
    String? confirm,
    bool? busy,
    AuthFailure? failure,
    bool clearFailure = false,
    bool? done,
  }) => PinChangeState(
    stage: stage ?? this.stage,
    current: current ?? this.current,
    fresh: fresh ?? this.fresh,
    confirm: confirm ?? this.confirm,
    busy: busy ?? this.busy,
    failure: clearFailure ? null : (failure ?? this.failure),
    done: done ?? this.done,
  );

  @override
  String toString() => 'PinChangeState(${stage.name})';
}

final pinChangeControllerProvider =
    NotifierProvider.autoDispose<PinChangeController, PinChangeState>(
      PinChangeController.new,
      name: 'pinChange',
    );

class PinChangeController extends Notifier<PinChangeState> {
  @override
  PinChangeState build() => const PinChangeState();

  void addDigit(String d) {
    if (state.busy || state.active.length >= PinPolicy.length) return;
    final next = state.active + d;
    state = _withActive(next).copyWith(clearFailure: true);
    if (next.length != PinPolicy.length) return;
    switch (state.stage) {
      case PinChangeStage.current:
        state = state.copyWith(stage: PinChangeStage.fresh);
      case PinChangeStage.fresh:
        if (!state.freshWeak && !state.sameAsCurrent) {
          state = state.copyWith(stage: PinChangeStage.confirm);
        }
      case PinChangeStage.confirm:
        if (!state.mismatch) unawaited(submit());
    }
  }

  void backspace() {
    if (state.busy) return;
    final a = state.active;
    if (a.isNotEmpty) {
      state = _withActive(
        a.substring(0, a.length - 1),
      ).copyWith(clearFailure: true);
      return;
    }
    // Ô trống → lùi một bước.
    switch (state.stage) {
      case PinChangeStage.current:
        return;
      case PinChangeStage.fresh:
        state = state.copyWith(stage: PinChangeStage.current);
      case PinChangeStage.confirm:
        state = state.copyWith(stage: PinChangeStage.fresh);
    }
  }

  PinChangeState _withActive(String v) => switch (state.stage) {
    PinChangeStage.current => state.copyWith(current: v),
    PinChangeStage.fresh => state.copyWith(fresh: v),
    PinChangeStage.confirm => state.copyWith(confirm: v),
  };

  bool get _ready =>
      state.current.length == PinPolicy.length &&
      state.fresh.length == PinPolicy.length &&
      !state.freshWeak &&
      !state.sameAsCurrent &&
      state.confirm.length == PinPolicy.length &&
      !state.mismatch;

  Future<void> submit() async {
    if (state.busy || !_ready) return;
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      await ref.read(changePinProvider)(
        currentPin: state.current,
        newPin: state.fresh,
      );
      if (!ref.mounted) return;
      ref.read(hapticProvider)();
      state = const PinChangeState(done: true);
    } on AuthFailure catch (f) {
      _fail(f);
    } on Exception {
      _fail(const Unknown());
    }
  }

  void _fail(AuthFailure f) {
    if (!ref.mounted) return;
    switch (f) {
      case PinInvalid() || PinLocked():
        // PIN hiện tại sai/khóa: quay về bước 1, xóa hết.
        state = PinChangeState(failure: f);
      case PinWeak():
        state = PinChangeState(
          stage: PinChangeStage.fresh,
          current: state.current,
          failure: f,
        );
      default:
        // Mất mạng / lỗi lạ: giữ nguyên để bấm ✓ thử lại.
        state = state.copyWith(busy: false, failure: f);
    }
  }
}
