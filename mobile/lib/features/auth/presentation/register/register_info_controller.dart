import 'dart:async';

import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Trạng thái form nhập thông tin hộ kinh doanh sau OTP đăng ký.
final class RegisterInfoFormState {
  const RegisterInfoFormState({
    this.fullName = '',
    this.shopName = '',
    this.address = '',
    this.industry = Industry.defaultIndustry,
    this.acceptedTermsAt,
    this.busy = false,
    this.failure,
  });

  final String fullName;
  final String shopName;
  final String address;
  final Industry industry;
  final DateTime? acceptedTermsAt;
  final bool busy;
  final AuthFailure? failure;

  bool get accepted => acceptedTermsAt != null;

  String? get nameError =>
      fullName.trim().isEmpty ? 'Vui lòng nhập họ và tên' : null;

  String? get shopNameError =>
      shopName.trim().isEmpty ? 'Vui lòng nhập tên quán' : null;

  bool get isValid => nameError == null && shopNameError == null && accepted;

  RegisterInfoFormState copyWith({
    String? fullName,
    String? shopName,
    String? address,
    Industry? industry,
    DateTime? acceptedTermsAt,
    bool clearAccepted = false,
    bool? busy,
    AuthFailure? failure,
    bool clearFailure = false,
  }) => RegisterInfoFormState(
    fullName: fullName ?? this.fullName,
    shopName: shopName ?? this.shopName,
    address: address ?? this.address,
    industry: industry ?? this.industry,
    acceptedTermsAt: clearAccepted
        ? null
        : (acceptedTermsAt ?? this.acceptedTermsAt),
    busy: busy ?? this.busy,
    failure: clearFailure ? null : (failure ?? this.failure),
  );
}

final registerInfoControllerProvider =
    NotifierProvider.autoDispose<RegisterInfoController, RegisterInfoFormState>(
      RegisterInfoController.new,
      name: 'registerInfoController',
    );

/// Bước cuối luồng đăng ký: nhập fullName, tên quán, địa chỉ, ngành →
/// gọi `register()` → lưu PIN + setup → `activate(setupDone + pinVerified)`
/// → router đưa vào /pos (không qua /onboarding).
class RegisterInfoController extends Notifier<RegisterInfoFormState> {
  @override
  RegisterInfoFormState build() => const RegisterInfoFormState();

  void setFullName(String v) =>
      state = state.copyWith(fullName: v, clearFailure: true);

  void setShopName(String v) =>
      state = state.copyWith(shopName: v, clearFailure: true);

  void setAddress(String v) =>
      state = state.copyWith(address: v, clearFailure: true);

  void setIndustry(Industry v) =>
      state = state.copyWith(industry: v, clearFailure: true);

  void setAccepted(bool value) {
    state = state.copyWith(
      acceptedTermsAt: value ? ref.read(clockProvider).nowUtc() : null,
      clearAccepted: !value,
      clearFailure: true,
    );
  }

  Future<void> submit() async {
    if (state.busy || !state.isValid) return;
    final pending = ref.read(registerPendingProvider);
    if (pending == null) {
      state = state.copyWith(failure: const SessionExpired());
      return;
    }
    // Không guard loginOnlineProvider ở đây: fake auth không cần mạng, và
    // nếu mạng thật thất bại thì try/catch bắt rồi hiện lỗi cho người dùng.
    // Guard im lặng (return không có error) khiến nút bấm không có phản hồi.
    // Banner offline trong UI đủ để cảnh báo khi mất kết nối.
    state = state.copyWith(busy: true, clearFailure: true);
    try {
      final session = await ref.read(registerProvider)(
        phone: pending.phone,
        fullName: state.fullName.trim(),
        taxCode: pending.draft.taxCode,
        acceptedTermsAt: state.acceptedTermsAt!,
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

      // Lưu thông tin hộ KD vào onboarding prefs.
      final setup = BusinessSetup(
        shopName: state.shopName.trim(),
        address: state.address.trim().isEmpty ? null : state.address.trim(),
        phone: pending.phone,
        industry: state.industry,
      );
      await ref.read(onboardingPrefsProvider).saveSetup(setup);
      if (!ref.mounted) return;
      await ref.read(onboardingPrefsProvider).markDone();
      if (!ref.mounted) return;

      // Form info đã thay bước onboarding riêng → đánh dấu setup xong
      // TRƯỚC activate. Nếu activate với setupDone=false rồi mới
      // completeHouseholdSetup, router có thể kịp đẩy /onboarding và kẹt
      // (onboarding + setupDone=true không redirect tiếp).
      final ready = session.copyWith(
        user: session.user.copyWith(householdSetupDone: true),
      );
      await ref.read(sessionStoreProvider).save(ready);
      if (!ref.mounted) return;
      await ref.read(authRepositoryProvider).markHouseholdSetupDone(ready);
      if (!ref.mounted) return;

      state = const RegisterInfoFormState();
      ref.read(hapticProvider)();
      ref.read(registerPendingProvider.notifier).set(null);
      ref.read(loginChallengeProvider.notifier).set(null);
      // pinVerified=true: vừa đặt PIN, không cần qua màn gate.
      // setupDone=true: lần redirect đầu tiên đi thẳng /pos.
      ref
          .read(authControllerProvider.notifier)
          .activate(ready, pinVerified: true);
    } on AuthFailure catch (f) {
      if (!ref.mounted) return;
      state = state.copyWith(busy: false, failure: f);
    } on Exception {
      if (!ref.mounted) return;
      state = state.copyWith(busy: false, failure: const Unknown());
    }
  }
}
