import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/presentation/onboarding_stepper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-12 · Chọn ngành hàng — bước 2 / 4.
///
/// Hiển thị 5 card nhóm ngành (ADR-012), pop về M-11 với giá trị đã chọn
/// thông qua
/// [businessSetupDraftProvider].
class IndustryScreen extends ConsumerStatefulWidget {
  const IndustryScreen({this.continueToDone = false, super.key});

  /// true khi đi từ "Tiếp theo" ở M-11: xác nhận xong sang M-13.
  /// false khi mở từ ô Ngành hàng: xác nhận xong pop về M-11.
  final bool continueToDone;

  static const Key ctaKey = ValueKey('industry-cta');

  @override
  ConsumerState<IndustryScreen> createState() => _IndustryScreenState();
}

class _IndustryScreenState extends ConsumerState<IndustryScreen> {
  late Industry _selected;
  static final _availableIndustries = Industry.values
      .where((industry) => industry != Industry.other).toList(growable: false);

  @override
  void initState() {
    super.initState();
    _selected = ref.read(businessSetupDraftProvider).industry;
  }

  void _confirm() {
    ref
        .read(businessSetupDraftProvider.notifier)
        .update((s) => s.copyWith(industry: _selected));
    // Đi từ "Tiếp theo" ở M-11 → tiếp sang M-13.
    if (widget.continueToDone) {
      unawaited(context.push(AppRoutes.onboardingDone));
      return;
    }
    // Mở từ ô Ngành hàng → pop về M-11 với giá trị đã chọn.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.onboardingInfo);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider.select((s) => s.value?.loginId), (
      previous,
      next,
    ) {
      if (previous != null && previous != next) {
        setState(
          () => _selected = ref.read(businessSetupDraftProvider).industry,
        );
      }
    });
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: const InkAppBar(
        title: 'Chọn ngành hàng',
        fallbackRoute: AppRoutes.onboardingInfo,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Stepper ────────────────────────────────────────────────────
          const SizedBox(height: 12),
          const OnboardingStepper(
            activeSteps: 2,
            caption: 'Bước 2 / 4 — Phân nhóm thuế theo ngành',
          ),
          const SizedBox(height: 16),
          // ── Danh sách ─────────────────────────────────────────────────
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.padding,
              ),
              itemCount: _availableIndustries.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, index) {
                final industry = _availableIndustries[index];
                final isSelected = industry == _selected;
                return _IndustryCard(
                  industry: industry,
                  isSelected: isSelected,
                  onTap: () => setState(() => _selected = industry),
                );
              },
            ),
          ),
          // ── Bottom CTA ────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.padding,
              8,
              AppSpacing.padding,
              8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    key: IndustryScreen.ctaKey,
                    onPressed: _availableIndustries.contains(_selected) ? _confirm : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: AppTypography.button.copyWith(fontSize: 15),
                    ),
                    child: const Text('Xác nhận ngành →'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tỷ lệ thuế cập nhật theo quy định 2026',
                  textAlign: TextAlign.center,
                  style: AppTypography.labelSmall.copyWith(
                    fontSize: 10,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Industry card ─────────────────────────────────────────────────────────────

/// Màu chữ trên nền primary của card được chọn.
const _darkCardText = Color(0xFFC9D6EA);

class _IndustryCard extends StatelessWidget {
  const _IndustryCard({
    required this.industry,
    required this.isSelected,
    required this.onTap,
  });

  final Industry industry;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 70,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.padding),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surface,
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.border,
            width: isSelected
                ? AppSpacing.focusBorderWidth
                : AppSpacing.borderWidth,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Text(industry.emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    industry.label,
                    style: AppTypography.bodyLarge.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: isSelected
                          ? AppColors.onPrimary
                          : AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    industry.taxSummary,
                    style: AppTypography.labelSmall.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w300,
                      color: isSelected
                          ? _darkCardText
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: AppColors.actionOrange,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check,
                  size: 14,
                  color: AppColors.onActionOrange,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
