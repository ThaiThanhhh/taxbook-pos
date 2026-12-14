import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/countdown_chip.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/phone_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-10a · Nhập số điện thoại. Một hành động chính: phím → trên bàn phím số.
class PhonePage extends ConsumerWidget {
  const PhonePage({super.key});

  static const String offlineText = 'Cần có mạng để nhận mã';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(phoneControllerProvider.select((s) => s.status), (_, status) {
      if (status is LoginCodeSent) context.go(AppRoutes.loginOtp);
    });

    final state = ref.watch(phoneControllerProvider);
    final controller = ref.read(phoneControllerProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;

    final failure = state.status is LoginFailure
        ? (state.status as LoginFailure).failure
        : null;
    final formatError = state.showFormatError;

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
                      'Nhập số điện thoại',
                      style: AppTypography.headlineSmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Chúng tôi gửi mã xác nhận qua tin nhắn',
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 24),
                    PhoneField(digits: state.digits, hasError: formatError),
                    const SizedBox(height: 8),
                    if (formatError)
                      const _ErrorLine(PhoneValidator.errorMessage)
                    else if (failure is RateLimited && state.retryAt != null)
                      CountdownBuilder(
                        until: state.retryAt!,
                        nowUtc: nowUtc,
                        onDone: controller.rateLimitElapsed,
                        builder: (_, remaining) => _ErrorLine(
                          'Bạn thử lại sau ${formatMmSs(remaining)}',
                        ),
                      )
                    else if (failure != null)
                      _ErrorLine(
                        '${authFailureText(failure, nowUtc: nowUtc())} '
                        'Bấm mũi tên để thử lại.',
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Bạn chưa có tài khoản?',
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.muted,
                          ),
                        ),
                        TextButton(
                          onPressed: state.isSending
                              ? null
                              : () => context.go(
                                  AppRoutes.register,
                                  extra: ref
                                      .read(phoneControllerProvider)
                                      .phone,
                                ),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            foregroundColor: AppColors.primaryHover,
                          ),
                          child: Text(
                            'Đăng ký',
                            style: AppTypography.labelLarge.copyWith(
                              color: AppColors.primaryHover,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const ValueKey('forgot-pin-link'),
                        onPressed: state.isSending
                            ? null
                            : () => context.go(
                                AppRoutes.pinForgot,
                                extra: ref.read(phoneControllerProvider).phone,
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
              onDigit: controller.addDigit,
              onBackspace: controller.backspace,
              onAction: controller.submit,
              actionIcon: Icons.arrow_forward,
              actionLabel: 'Nhận mã xác nhận',
              actionEnabled: state.isValid && online && !state.isRateLimited,
              actionLoading: state.isSending,
            ),
          ],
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
