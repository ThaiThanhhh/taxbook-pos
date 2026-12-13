import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/app_logger.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/presentation/onboarding_stepper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-13 · Hoàn tất thiết lập — bước 4 / 4.
class SetupDoneScreen extends ConsumerStatefulWidget {
  const SetupDoneScreen({super.key});

  static const Key ctaKey = ValueKey('setup-done-cta');

  @override
  ConsumerState<SetupDoneScreen> createState() => _SetupDoneScreenState();
}

class _SetupDoneScreenState extends ConsumerState<SetupDoneScreen> {
  bool _busy = false;

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);

    final draft = ref.read(businessSetupDraftProvider);
    final setup =
        draft.toSetupOrNull() ??
        BusinessSetup(
          shopName: draft.shopName.isEmpty ? 'Quán của tôi' : draft.shopName,
          address: draft.address.isEmpty ? null : draft.address,
          phone: draft.phone,
          industry: draft.industry,
        );

    try {
      final prefs = ref.read(onboardingPrefsProvider);
      await prefs.saveSetup(setup);
      await prefs.markDone();
      // Guard chỉ cho vào /pos khi hộ đã thiết lập; state đổi → tự chuyển màn.
      await ref.read(authControllerProvider.notifier).completeHouseholdSetup();
    } catch (e, st) {
      AppLogger.e('SetupDone: persist failed', error: e, stackTrace: st);
    }

    if (!mounted) return;
    context.go(AppRoutes.sales);
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(businessSetupDraftProvider);
    final industry = draft.industry;
    final shopName = draft.shopName.trim().isEmpty
        ? 'Quán của tôi'
        : draft.shopName.trim();
    final phone = draft.phone.trim().isEmpty ? '—' : draft.phone.trim();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: const InkAppBar(
        title: 'Hoàn tất',
        fallbackRoute: AppRoutes.onboardingInfo,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Stepper (tất cả active) ──────────────────────────────────
          const SizedBox(height: 12),
          const OnboardingStepper(
            activeSteps: 4,
            caption: 'Bước 4 / 4 — Xác nhận & hoàn tất',
          ),
          const SizedBox(height: 10),
          // ── Body ─────────────────────────────────────────────────────
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.padding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Summary card
                  _SummaryCard(
                    shopName: shopName,
                    phone: phone,
                    industry: industry,
                  ),
                  const SizedBox(height: 20),
                  // Checklist
                  const _ChecklistSection(),
                  const SizedBox(height: 16),
                  // Success banner
                  _SuccessBanner(industry: industry),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          // ── Bottom CTA ───────────────────────────────────────────────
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
                  height: 56,
                  child: FilledButton(
                    key: SetupDoneScreen.ctaKey,
                    onPressed: _busy ? null : () => unawaited(_start()),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.actionOrange,
                      foregroundColor: AppColors.onActionOrange,
                      disabledBackgroundColor: AppColors.disabledBackground,
                      disabledForegroundColor: AppColors.onDisabled,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: AppTypography.button.copyWith(fontSize: 16),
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
                        : const Text('Vào bán hàng ngay →'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Thêm sản phẩm thật sau trong tab Sản phẩm',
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

// ── Summary card ─────────────────────────────────────────────────────────────

const _darkCardText = Color(0xFFC9D6EA);

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.shopName,
    required this.phone,
    required this.industry,
  });

  final String shopName;
  final String phone;
  final Industry industry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hàng 1: tên quán
          Text(
            shopName,
            style: AppTypography.titleSmall.copyWith(
              fontSize: 18,
              color: AppColors.onPrimary,
            ),
          ),
          const SizedBox(height: 4),
          // Hàng 2: sdt · ngành
          Text(
            '$phone · ${industry.label}',
            style: AppTypography.labelSmall.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w300,
              color: _darkCardText,
            ),
          ),
          const SizedBox(height: 2),
          // Hàng 3: thuế
          Text(
            'Khoán · ${industry.taxSummary}',
            style: AppTypography.labelSmall.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w300,
              color: _darkCardText,
            ),
          ),
          const SizedBox(height: 14),
          // Divider
          Divider(color: AppColors.border.withValues(alpha: 0.3), height: 1),
          const SizedBox(height: 14),
          // Info rows
          _infoRow('Sản phẩm mẫu', industry.sampleProductLine),
          const SizedBox(height: 8),
          _infoRow('Hóa đơn điện tử', 'Sandbox — phát hành thử'),
          const SizedBox(height: 8),
          _infoRow('Đồng bộ', 'Tự động khi có mạng'),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTypography.labelSmall.copyWith(
            fontSize: 10.5,
            fontWeight: FontWeight.w300,
            color: _darkCardText,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTypography.labelSmall.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppColors.onPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Checklist section ─────────────────────────────────────────────────────────

class _ChecklistSection extends StatelessWidget {
  const _ChecklistSection();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        _CheckItem(label: 'Thông tin quán', done: true),
        SizedBox(height: 10),
        _CheckItem(label: 'Chọn ngành hàng', done: true),
        SizedBox(height: 10),
        _CheckItem(label: 'Dữ liệu mẫu', done: true),
        SizedBox(height: 10),
        _CheckItem(label: 'Thêm sản phẩm thật', done: false),
      ],
    );
  }
}

class _CheckItem extends StatelessWidget {
  const _CheckItem({required this.label, required this.done});

  final String label;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: done ? AppColors.successContainer : const Color(0xFFE6F4F1),
            shape: BoxShape.circle,
          ),
          child: done
              ? const Icon(Icons.check, size: 14, color: AppColors.success)
              : null,
        ),
        const SizedBox(width: 12),
        Text(
          label,
          style: AppTypography.bodyMedium.copyWith(
            color: done ? AppColors.textPrimary : AppColors.textSecondary,
            fontWeight: done ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    );
  }
}

// ── Success banner ────────────────────────────────────────────────────────────

class _SuccessBanner extends StatelessWidget {
  const _SuccessBanner({required this.industry});

  final Industry industry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.padding,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: AppColors.successContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '✅  ${industry.sampleProductCount} sản phẩm mẫu đã được nạp',
            style: AppTypography.bodyMedium.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.success,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Bạn có thể xóa và nhập sản phẩm thật sau trong Cài đặt',
            style: AppTypography.labelSmall.copyWith(
              fontSize: 9.5,
              color: AppColors.success,
            ),
          ),
        ],
      ),
    );
  }
}
