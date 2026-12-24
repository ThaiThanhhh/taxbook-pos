import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/widgets/double_back_exit.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/presentation/login/login_controller.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/phone_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Màn đăng nhập mới: SĐT (bàn phím số) + Mã PIN (1 lần) → OTP.
///
/// Đủ 10 số thì con trỏ vẫn ở ô SĐT; gõ thêm báo lỗi. Bấm hàng PIN thì mới
/// nhập PIN. Đủ 6 số PIN cũng vậy: con trỏ đứng ở ô cuối, không tự nhảy.
class LoginPage extends ConsumerWidget {
  const LoginPage({super.key});

  static const String offlineText = 'Cần có mạng để nhận mã';
  static const String pinWrongText = 'Chưa có tài khoản hoặc sai mã PIN';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(loginControllerProvider.select((s) => s.status), (_, status) {
      // Đủ SĐT + PIN đã qua kiểm cục bộ → sang màn nhập mã.
      if (status is LoginCodeSent) unawaited(context.push(AppRoutes.loginOtp));
    });

    final state = ref.watch(loginControllerProvider);
    final controller = ref.read(loginControllerProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;

    final failure = state.status is LoginFailure
        ? (state.status as LoginFailure).failure
        : null;
    final pinWrong = state.pinError != null;

    return DoubleBackExit(
      child: Scaffold(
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
                        'Đăng nhập',
                        style: AppTypography.headlineSmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Nhập số điện thoại và mã PIN của bạn',
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 24),
                      PhoneField(
                        digits: state.digits,
                        hasError: state.showPhoneError || state.phoneOverflow,
                        focused: state.phoneFocused,
                        onTap: controller.focusPhone,
                      ),
                      const SizedBox(height: 8),
                      if (state.phoneOverflow)
                        const _ErrorLine(PhoneValidator.overflowMessage)
                      else if (state.showPhoneError)
                        const _ErrorLine(PhoneValidator.errorMessage),
                      const SizedBox(height: 16),
                      GestureDetector(
                        onTap: controller.focusPin,
                        behavior: HitTestBehavior.opaque,
                        child: Text(
                          'Mã PIN',
                          style: AppTypography.bodyMedium.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: OtpBoxes(
                          key: const ValueKey('login-pin-boxes'),
                          code: state.pin,
                          obscure: true,
                          noun: 'Mã PIN',
                          blinkCursor: false,
                          dimmed: state.isSending,
                          hasError: pinWrong || state.pinOverflow,
                          focused: !state.phoneFocused,
                          errorVersion: pinWrong ? 1 : 0,
                          onTap: controller.focusPin,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (state.pinOverflow)
                        const _ErrorLine(PinPolicy.overflowMessage)
                      else if (pinWrong)
                        const _ErrorLine(LoginPage.pinWrongText)
                      else if (failure != null)
                        _ErrorLine(authFailureText(failure, nowUtc: nowUtc())),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: const ValueKey('forgot-pin-link'),
                          onPressed: state.isSending
                              ? null
                              : () => context.push(
                                  AppRoutes.pinForgot,
                                  extra: state.phone,
                                ),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: AppColors.primaryHover,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            'Quên mã PIN?',
                            style: AppTypography.labelLarge.copyWith(
                              color: AppColors.primaryHover,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Numpad(
                enabled: !state.isSending,
                onDigit: state.phoneFocused
                    ? controller.addPhoneDigit
                    : controller.addPinDigit,
                onBackspace: state.phoneFocused
                    ? controller.backspacePhone
                    : controller.backspacePin,
                onAction: () => unawaited(controller.submit()),
                actionIcon: Icons.arrow_forward,
                actionLabel: 'Nhận mã xác nhận',
                actionEnabled: state.canSubmit && online,
                actionLoading: state.isSending,
              ),
            ],
          ),
        ),
      ),
    );
  }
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
