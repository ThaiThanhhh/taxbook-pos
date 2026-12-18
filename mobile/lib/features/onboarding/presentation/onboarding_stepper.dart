import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Thanh stepper dùng chung cho M-11 / M-12 / M-13.
///
/// 4 thanh progress ngang, mỗi thanh 72×6 radius 3, cách nhau 14,
/// nằm ngay dưới AppBar. `activeSteps` = số thanh tô màu primary,
/// các thanh còn lại màu viền nhạt. Màn gọi với 1 / 2 / 4 tương ứng
/// bước 1 / 2 / hoàn tất.
class OnboardingStepper extends StatelessWidget {
  const OnboardingStepper({
    required this.activeSteps,
    required this.caption,
    super.key,
  });

  /// 1 (M-11), 2 (M-12), 4 (M-13).
  final int activeSteps;

  /// Nhãn nhỏ dưới stepper, ví dụ "Bước 1 / 4 — Tên & liên hệ".
  final String caption;

  static const int totalSteps = 4;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.padding),
          child: Row(
            children: [
              for (var i = 0; i < totalSteps; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(
                  child: Container(
                    height: 6,
                    constraints: const BoxConstraints(maxWidth: 72),
                    decoration: BoxDecoration(
                      color: i < activeSteps
                          ? AppColors.primary
                          : AppColors.border,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.padding),
          child: Text(
            caption,
            style: AppTypography.labelSmall.copyWith(
              fontSize: 10.5,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// AppBar nền trắng của luồng onboarding: nút ← màu ink, tiêu đề 19 bold ink.
/// Theme mặc định tô AppBar màu primary nên các màn này cần override riêng.
class InkAppBar extends StatelessWidget implements PreferredSizeWidget {
  const InkAppBar({required this.title, this.fallbackRoute, super.key});

  final String title;

  /// Route đi tới khi không còn màn trước để pop (vd. M-11 mở bằng go).
  final String? fallbackRoute;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: AppColors.surface,
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
        onPressed: () {
          if (context.canPop()) {
            context.pop();
          } else if (fallbackRoute != null) {
            context.go(fallbackRoute!);
          }
        },
      ),
      title: Text(
        title,
        style: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}
