import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/app_logger.dart';
import 'package:dt13_pos/core/widgets/double_back_exit.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Màn chào mừng (M-14 / f19). Hiển thị khi người dùng chưa hoàn tất onboarding.
///
/// Nút CTA → đẩy sang M-11 để bắt đầu luồng thiết lập 4 bước.
/// Link "Bỏ qua" → markDone() rồi vào /sales ngay (người dùng tự điền sau).
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  static const Key ctaKey = ValueKey('welcome-cta');
  static const Key skipKey = ValueKey('welcome-skip');

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _busy = false;

  Future<void> _proceed({required bool skip}) async {
    if (_busy) return;
    setState(() => _busy = true);
    if (skip) {
      try {
        await ref.read(onboardingPrefsProvider).markDone();
        await ref
            .read(authControllerProvider.notifier)
            .completeHouseholdSetup();
      } catch (e, st) {
        AppLogger.e('markDone failed', error: e, stackTrace: st);
      }
      if (!mounted) return;
      context.go(AppRoutes.home);
      return;
    }
    // CTA → bắt đầu luồng onboarding M-11 → M-13. Chưa markDone ở đây:
    // splash sẽ đưa người dùng quay lại M-11 nếu chưa hoàn tất.
    unawaited(context.push(AppRoutes.onboardingInfo));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return DoubleBackExit(
      child: Scaffold(
        backgroundColor: AppColors.surface,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Hero ──────────────────────────────────────────────────────────
              Expanded(flex: 4, child: _HeroSection()),
              // ── Body ──────────────────────────────────────────────────────────
              Expanded(
                flex: 6,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 8),
                      Text(
                        'Chào mừng bạn!',
                        style: AppTypography.headlineLarge.copyWith(
                          fontSize: 30,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Chỉ cần 3 phút thiết lập, bạn có thể bắt đầu bán hàng ngay.',
                        style: AppTypography.bodyLarge.copyWith(
                          fontSize: 15,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 24),
                      const _StepItem(step: 1, text: 'Nhập thông tin chủ hộ'),
                      const SizedBox(height: 14),
                      const _StepItem(
                        step: 2,
                        text: 'Chọn ngành hàng kinh doanh',
                      ),
                      const SizedBox(height: 14),
                      const _StepItem(
                        step: 3,
                        text: 'Thêm sản phẩm / dịch vụ đầu tiên',
                      ),
                      const SizedBox(height: 14),
                      const _StepItem(step: 4, text: 'Bắt đầu bán hàng'),
                      const SizedBox(height: 32),
                      // CTA cam ─────────────────────────────────────────────────
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: FilledButton(
                          key: WelcomeScreen.ctaKey,
                          onPressed: _busy
                              ? null
                              : () => unawaited(_proceed(skip: false)),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.actionOrange,
                            foregroundColor: AppColors.onActionOrange,
                            disabledBackgroundColor:
                                AppColors.disabledBackground,
                            disabledForegroundColor: AppColors.onDisabled,
                            elevation: 0,
                            shape: const RoundedRectangleBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(AppSpacing.radius + 4),
                              ),
                            ),
                            textStyle: AppTypography.button.copyWith(
                              fontSize: 15,
                            ),
                          ),
                          child: _busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: AppColors.onActionOrange,
                                  ),
                                )
                              : const Text('Bắt đầu thiết lập →'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Skip link ───────────────────────────────────────────────
                      Center(
                        child: TextButton(
                          key: WelcomeScreen.skipKey,
                          onPressed: _busy
                              ? null
                              : () => unawaited(_proceed(skip: true)),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.textSecondary,
                            textStyle: AppTypography.labelSmall.copyWith(
                              fontSize: 12,
                            ),
                            minimumSize: const Size(
                              AppSpacing.minTapTarget,
                              AppSpacing.minTapTarget,
                            ),
                          ),
                          child: const Text('Thiết lập sau'),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Hero section ────────────────────────────────────────────────────────────
class _HeroSection extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.primaryContainer,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Bubble cam nhạt góc trên trái
          Positioned(
            top: 24,
            left: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.warningContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'Bán là có sổ!',
                style: AppTypography.labelMedium.copyWith(
                  color: AppColors.warning,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          // Minh họa trung tâm: điện thoại + hóa đơn + check
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.border.withValues(alpha: 0.5),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.receipt_long_outlined,
                      size: 52,
                      color: AppColors.primary,
                    ),
                  ),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                      color: AppColors.success,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check,
                      size: 18,
                      color: AppColors.onSuccess,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Step item ────────────────────────────────────────────────────────────────
class _StepItem extends StatelessWidget {
  const _StepItem({required this.step, required this.text});

  final int step;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: const BoxDecoration(
            color: AppColors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              '$step',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: AppTypography.bodyMedium.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}
