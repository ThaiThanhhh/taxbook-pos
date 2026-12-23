import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/presentation/onboarding_stepper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-11 · Thông tin hộ KD — bước 1 / 4 của luồng onboarding.
class BusinessInfoScreen extends ConsumerStatefulWidget {
  const BusinessInfoScreen({super.key});

  static const Key ctaKey = ValueKey('biz-info-cta');
  static const Key shopNameFieldKey = ValueKey('biz-info-shop-name');
  static const Key industryFieldKey = ValueKey('biz-info-industry');

  @override
  ConsumerState<BusinessInfoScreen> createState() => _BusinessInfoScreenState();
}

class _BusinessInfoScreenState extends ConsumerState<BusinessInfoScreen> {
  final _shopNameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  String? _shopNameError;

  @override
  void initState() {
    super.initState();
    // Nạp lại draft nếu người dùng quay về từ M-12.
    final draft = ref.read(businessSetupDraftProvider);
    _shopNameCtrl.text = draft.shopName;
    _addressCtrl.text = draft.address;
    _phoneCtrl.text = draft.phone;
  }

  @override
  void dispose() {
    _shopNameCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  void _syncDraft() {
    ref
        .read(businessSetupDraftProvider.notifier)
        .update(
          (s) => s.copyWith(
            shopName: _shopNameCtrl.text,
            address: _addressCtrl.text,
            phone: _phoneCtrl.text,
          ),
        );
  }

  void _onNext() {
    _syncDraft();
    final name = _shopNameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _shopNameError = 'Tên quán không được để trống');
      return;
    }
    setState(() => _shopNameError = null);
    // "Tiếp theo" đi tiếp M-12 rồi M-13 (extra = true).
    unawaited(context.push(AppRoutes.onboardingIndustry, extra: true));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider.select((s) => s.value?.loginId), (
      previous,
      next,
    ) {
      if (previous == null || previous == next) return;
      _shopNameCtrl.clear();
      _addressCtrl.clear();
      _phoneCtrl.clear();
    });
    final draft = ref.watch(businessSetupDraftProvider);
    final industryLabel = draft.industry.label;

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: const InkAppBar(
        title: 'Thông tin quán',
        fallbackRoute: AppRoutes.onboarding,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Stepper ──────────────────────────────────────────────────────
          const SizedBox(height: 12),
          const OnboardingStepper(
            activeSteps: 1,
            caption: 'Bước 1 / 4 — Tên & liên hệ',
          ),
          const SizedBox(height: 16),
          // ── Form ─────────────────────────────────────────────────────────
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.padding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Tên quán
                  AppTextField(
                    key: BusinessInfoScreen.shopNameFieldKey,
                    controller: _shopNameCtrl,
                    label: 'Tên quán *',
                    hint: 'VD: Quán Cơm Tấm 68',
                    errorText: _shopNameError,
                    onChanged: (_) {
                      if (_shopNameError != null) {
                        setState(() => _shopNameError = null);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  // 2. Địa chỉ
                  AppTextField(
                    controller: _addressCtrl,
                    label: 'Địa chỉ',
                    hint: 'VD: 68 Trần Hưng Đạo, Q.1',
                  ),
                  const SizedBox(height: 16),
                  // 3. Số điện thoại
                  AppTextField(
                    controller: _phoneCtrl,
                    label: 'Số điện thoại',
                    hint: '0901 234 567',
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 16),
                  // 4. Ngành hàng (readonly → đẩy M-12)
                  _IndustryReadonlyField(
                    key: BusinessInfoScreen.industryFieldKey,
                    label: industryLabel,
                    hasSelection: true, // luôn có mặc định F&B
                    onTap: () {
                      _syncDraft();
                      unawaited(context.push(AppRoutes.onboardingIndustry));
                    },
                  ),
                  const SizedBox(height: 16),
                  // 5. Phương pháp tính thuế (readonly, chỉ 1 lựa chọn v1)
                  const _ReadonlyDropdown(
                    label: 'Phương pháp tính thuế',
                    value: 'Khoán (theo tỷ lệ % doanh thu)',
                  ),
                  const SizedBox(height: 16),
                  // Banner cảnh báo
                  const _WarningBanner(),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          // ── Bottom CTA ───────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.padding,
              0,
              AppSpacing.padding,
              8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    key: BusinessInfoScreen.ctaKey,
                    onPressed: _onNext,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: AppTypography.button.copyWith(fontSize: 15),
                    ),
                    child: const Text('Tiếp theo →'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Bước 1 · 4 bước còn lại',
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

// ── Ngành hàng readonly field ─────────────────────────────────────────────────

class _IndustryReadonlyField extends StatelessWidget {
  const _IndustryReadonlyField({
    required this.label,
    required this.hasSelection,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool hasSelection;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = hasSelection
        ? AppColors.primary
        : AppColors.inputBorder;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Ngành hàng', style: AppTypography.labelLarge),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: onTap,
          child: Container(
            height: AppSpacing.fieldHeight,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.padding),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border.all(
                color: borderColor,
                width: hasSelection
                    ? AppSpacing.focusBorderWidth
                    : AppSpacing.borderWidth,
              ),
              borderRadius: BorderRadius.circular(AppSpacing.radius),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: AppTypography.bodyLarge.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const Text(
                  '▼',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Chọn ở bước tiếp theo',
          style: AppTypography.labelSmall.copyWith(
            fontSize: 10.5,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

// ── Readonly dropdown (phương pháp thuế) ─────────────────────────────────────

class _ReadonlyDropdown extends StatelessWidget {
  const _ReadonlyDropdown({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTypography.labelLarge),
        const SizedBox(height: 8),
        Container(
          height: AppSpacing.fieldHeight,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.padding),
          decoration: BoxDecoration(
            color: AppColors.disabledBackground,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(AppSpacing.radius),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value,
                  style: AppTypography.bodyLarge.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const Text(
                '▼',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Warning banner ────────────────────────────────────────────────────────────

class _WarningBanner extends StatelessWidget {
  const _WarningBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.padding),
      decoration: BoxDecoration(
        color: AppColors.warningContainer,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
      ),
      alignment: Alignment.centerLeft,
      child: Text(
        '⚠ Bạn có thể đổi sau trong Tùy chỉnh',
        style: AppTypography.labelSmall.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: AppColors.warning,
        ),
      ),
    );
  }
}
