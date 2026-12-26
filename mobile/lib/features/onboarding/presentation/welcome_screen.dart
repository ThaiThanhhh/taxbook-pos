import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_onboarding.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Màn chào mừng (M-14 / f19). Hiển thị khi người dùng chưa hoàn tất onboarding.
///
/// Nút CTA → đẩy sang M-11 để bắt đầu luồng thiết lập 4 bước.
/// Chỉ Fake Auth cho phép bỏ qua bước thiết lập.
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
    if (_busy || (skip && !ref.read(fakeAuthActiveProvider))) return;
    setState(() => _busy = true);
    if (skip) {
      try {
        await ref.read(onboardingPrefsProvider).markDone();
        if (!mounted) return;
        await ref
            .read(authControllerProvider.notifier)
            .completeHouseholdSetup();
      } catch (_) {
        // Fake Auth keeps its offline skip behavior even without local storage.
      }
      if (!mounted) return;
      context.go(AppRoutes.home);
      return;
    }
    // CTA → bắt đầu luồng onboarding M-11 → M-13. Chưa markDone ở đây:
    // splash sẽ đưa người dùng quay lại M-11 nếu chưa hoàn tất.
    context.go(AppRoutes.onboardingInfo);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider).value;
    if (!ref.watch(fakeAuthActiveProvider) &&
        (auth?.checkingHousehold == true || auth?.user?.isOwner == false)) {
      final checking = auth?.checkingHousehold == true;
      final loading = checking && ref.watch(restoreHouseholdProvider).isLoading;
      return Scaffold(
        backgroundColor: AppColors.surface,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    !checking
                        ? 'Vui lòng chờ chủ hộ hoàn tất thiết lập cửa hàng.'
                        : loading
                        ? 'Đang kiểm tra thông tin cửa hàng…'
                        : 'Chưa thể xác minh trạng thái cửa hàng. Vui lòng thử lại.',
                    textAlign: TextAlign.center,
                  ),
                  if (checking && !loading)
                    FilledButton(
                      onPressed: () => ref.invalidate(restoreHouseholdProvider),
                      child: const Text('Thử lại'),
                    ),
                  TextButton(
                    onPressed: () =>
                        ref.read(authControllerProvider.notifier).logout(),
                    child: const Text('Đăng xuất'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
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
                    const _BenefitRow(text: 'Bán được ngay khi mất mạng'),
                    const SizedBox(height: 14),
                    const _BenefitRow(text: 'Hóa đơn tự cấp số'),
                    const SizedBox(height: 14),
                    const _BenefitRow(text: 'Thuế tính sẵn, không lo sai'),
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
                          disabledBackgroundColor: AppColors.disabledBackground,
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
                    if (ref.watch(fakeAuthActiveProvider))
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
                          child: const Text('Bỏ qua — tôi tự điền sau'),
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

// ── Benefit row ─────────────────────────────────────────────────────────────
class _BenefitRow extends StatelessWidget {
  const _BenefitRow({required this.text});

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
            color: AppColors.successContainer,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check, size: 16, color: AppColors.success),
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
