import 'dart:async';

import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Trạng thái form "Thông tin chủ hộ" sau OTP đăng ký: chỉ có tên chủ hộ.
final class RegisterInfoFormState {
  const RegisterInfoFormState({
    this.fullName = '',
    this.busy = false,
    this.failure,
  });

  final String fullName;
  final bool busy;
  final AuthFailure? failure;

  String? get nameError =>
      fullName.trim().isEmpty ? 'Vui lòng nhập tên chủ hộ' : null;

  bool get isValid => nameError == null;

  RegisterInfoFormState copyWith({
    String? fullName,
    bool? busy,
    AuthFailure? failure,
    bool clearFailure = false,
  }) => RegisterInfoFormState(
    fullName: fullName ?? this.fullName,
    busy: busy ?? this.busy,
    failure: clearFailure ? null : (failure ?? this.failure),
  );
}

final registerInfoControllerProvider =
    NotifierProvider.autoDispose<RegisterInfoController, RegisterInfoFormState>(
      RegisterInfoController.new,
      name: 'registerInfoController',
    );

/// Bước cuối luồng đăng ký: nhập tên chủ hộ → `register()` → lưu hash PIN →
/// `activate(...)`. Hộ chưa thiết lập nên router đưa sang `/onboarding`
/// (màn "Bắt đầu thiết lập"); người dùng có thể bấm "Thiết lập sau".
class RegisterInfoController extends Notifier<RegisterInfoFormState> {
  @override
  RegisterInfoFormState build() => const RegisterInfoFormState();

  void setFullName(String v) =>
      state = state.copyWith(fullName: v, clearFailure: true);

  Future<void> submit() async {
    if (state.busy || !state.isValid) return;
    final pending = ref.read(registerPendingProvider);
    if (pending == null) {
      state = state.copyWith(failure: const SessionExpired());
      return;
    }
    // Không guard loginOnlineProvider ở đây: fake auth không cần mạng, và
    // nếu mạng thật thất bại thì try/catch bắt rồi hiện lỗi cho người dùng.
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      final session = await ref.read(registerProvider)(
        phone: pending.phone,
        fullName: state.fullName.trim(),
        taxCode: pending.draft.taxCode,
        // Màn chỉ còn 1 ô nên không có checkbox điều khoản: ghi nhận thời điểm
        // bấm "Tiếp tục" làm thời điểm đồng ý (server yêu cầu trường này).
        acceptedTermsAt: ref.read(clockProvider).nowUtc(),
        verificationToken: pending.verificationToken,
        pin: pending.draft.pin ?? '',
      );
      if (!ref.mounted) return;

      // Lưu PIN băm vào kho thiết bị.
      final pin = pending.draft.pin;
      if (pin != null && pin.isNotEmpty) {
        await ref
            .read(localPinStoreProvider)
            .saveHash(pending.phone, PinHasher.hash(pin));
        if (!ref.mounted) return;
      }

      state = const RegisterInfoFormState();
      ref.read(hapticProvider)();
      ref.read(registerPendingProvider.notifier).set(null);
      ref.read(loginChallengeProvider.notifier).set(null);
      // pinVerified=true: vừa đặt PIN, không cần qua màn gate. Hộ chưa thiết
      // lập → guard đưa sang /onboarding (Bắt đầu thiết lập).
      ref
          .read(authControllerProvider.notifier)
          .activate(session, pinVerified: true);
    } on AuthFailure catch (f) {
      if (!ref.mounted) return;
      state = state.copyWith(busy: false, failure: f);
    } on Exception {
      if (!ref.mounted) return;
      state = state.copyWith(busy: false, failure: const Unknown());
    }
  }
}
