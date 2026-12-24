import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/register/auth_register_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/phone_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Màn đăng ký mới: SĐT (bàn phím số) + Mã PIN (2 lần) → OTP.
class AuthRegisterPage extends ConsumerWidget {
  const AuthRegisterPage({super.key});

  static const String offlineText = 'Cần có mạng để nhận mã';
  static const String weakText = 'PIN quá dễ đoán';
  static const String mismatchText = 'Hai lần nhập PIN chưa giống nhau';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(authRegisterControllerProvider.select((s) => s.status), (
      _,
      status,
    ) {
      // SĐT + PIN×2 đã gửi mã xong → sang màn nhập mã (đăng ký).
      if (status is LoginCodeSent) unawaited(context.push(AppRoutes.loginOtp));
    });

    final state = ref.watch(authRegisterControllerProvider);
    final controller = ref.read(authRegisterControllerProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;

    final failure = state.failure;
    final weak = state.pinWeak;
    final phoneRow = state.row == AuthInputRow.phone;
    final pinRow = state.row == AuthInputRow.pin;
    final confirmRow = state.row == AuthInputRow.confirm;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            if (!online) const OfflineBanner(text: offlineText),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Đăng ký tài khoản',
                      style: AppTypography.headlineSmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Nhập số điện thoại và tạo mã PIN (6 số) để đăng nhập',
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 24),
                    PhoneField(
                      digits: state.digits,
                      hasError:
                          state.showPhoneError || (state.overflow && phoneRow),
                      focused: phoneRow,
                      onTap: controller.focusPhone,
                    ),
                    const SizedBox(height: 8),
                    if (state.overflow && phoneRow)
                      const _ErrorLine(PhoneValidator.overflowMessage)
                    else if (state.showPhoneError)
                      const _ErrorLine(PhoneValidator.errorMessage),
                    const SizedBox(height: 16),
                    GestureDetector(
                      onTap: controller.focusPin,
                      behavior: HitTestBehavior.opaque,
                      child: const _Label('Mã PIN'),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: OtpBoxes(
                        key: const ValueKey('reg-pin-boxes'),
                        code: state.pin,
                        obscure: true,
                        noun: 'Mã PIN',
                        blinkCursor: false,
                        dimmed: state.isSending,
                        hasError: weak || (state.overflow && pinRow),
                        focused: pinRow,
                        errorVersion: weak ? 1 : 0,
                        onTap: controller.focusPin,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (weak)
                      const _ErrorLine(weakText)
                    else if (state.overflow && pinRow)
                      const _ErrorLine(PinPolicy.overflowMessage),
                    const SizedBox(height: 16),
                    GestureDetector(
                      onTap: controller.focusConfirm,
                      behavior: HitTestBehavior.opaque,
                      child: const _Label('Nhập lại mã PIN'),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: OtpBoxes(
                        key: const ValueKey('reg-pin-confirm-boxes'),
                        code: state.pinConfirm,
                        obscure: true,
                        noun: 'Mã PIN nhập lại',
                        blinkCursor: false,
                        dimmed: state.isSending,
                        hasError:
                            state.pinMismatch || (state.overflow && confirmRow),
                        focused: confirmRow,
                        errorVersion: state.pinMismatch ? 1 : 0,
                        onTap: controller.focusConfirm,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (state.overflow && confirmRow)
                      const _ErrorLine(PinPolicy.overflowMessage)
                    else if (state.pinMismatch)
                      const _ErrorLine(mismatchText)
                    else if (failure != null)
                      _ErrorLine(authFailureText(failure, nowUtc: nowUtc())),
                  ],
                ),
              ),
            ),
            Numpad(
              enabled: !state.isSending,
              onDigit: controller.addDigit,
              onBackspace: controller.backspace,
              onAction: () => unawaited(controller.submit()),
              actionIcon: Icons.arrow_forward,
              actionLabel: 'Tiếp tục',
              actionEnabled: state.canSubmit && online,
              actionLoading: state.isSending,
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTypography.bodyMedium.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.muted,
    ),
  );
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      style: AppTypography.bodyMedium.copyWith(
        fontSize: 13,
        color: AppColors.error,
      ),
    ),
  );
}
