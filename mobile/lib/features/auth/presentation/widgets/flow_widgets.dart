import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/countdown_chip.dart';
import 'package:flutter/material.dart';

/// Hình minh họa M-10e: vòng tròn primarySoft 120 dp, ổ khóa primary.
class LockIllustration extends StatelessWidget {
  const LockIllustration({super.key});

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('lock-illustration'),
    width: 120,
    height: 120,
    decoration: const BoxDecoration(
      color: AppColors.primarySoft,
      shape: BoxShape.circle,
    ),
    child: const ExcludeSemantics(
      child: Icon(Icons.lock_outline, size: 56, color: AppColors.primary),
    ),
  );
}

/// Timeline dọc nhiều bước. Bước đã tới (kể cả bước hiện tại) chấm primary,
/// các bước sau chấm line. [current] tính từ 0.
class FlowTimeline extends StatelessWidget {
  const FlowTimeline({required this.steps, required this.current, super.key});

  final List<String> steps;
  final int current;

  static const double dot = 28;
  static const double gap = 20;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < steps.length; i++) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              key: ValueKey('timeline-dot-$i'),
              width: dot,
              height: dot,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i <= current ? AppColors.primary : AppColors.line,
                shape: BoxShape.circle,
              ),
              child: Text(
                '${i + 1}',
                style: AppTypography.labelLarge.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: i <= current ? AppColors.onPrimary : AppColors.muted,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                steps[i],
                style: AppTypography.bodyLarge.copyWith(
                  fontSize: 16,
                  fontWeight: i == current ? FontWeight.w700 : FontWeight.w400,
                  color: i == current ? AppColors.ink : AppColors.muted,
                ),
              ),
            ),
          ],
        ),
        if (i < steps.length - 1)
          Padding(
            padding: const EdgeInsets.only(left: dot / 2 - 1),
            child: Container(
              key: ValueKey('timeline-line-$i'),
              width: 2,
              height: gap,
              color: i < current ? AppColors.primary : AppColors.line,
            ),
          ),
      ],
    ],
  );
}

/// Thẻ "Số hiện tại" đã xác minh: nền successLight, dấu ✓ success.
class VerifiedPhoneCard extends StatelessWidget {
  const VerifiedPhoneCard({required this.maskedPhone, super.key});

  final String maskedPhone;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Số hiện tại $maskedPhone, đã xác minh',
    excludeSemantics: true,
    child: Container(
      key: const ValueKey('current-phone-card'),
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: AppColors.successLight,
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: AppColors.success, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Số hiện tại',
                  style: AppTypography.bodyMedium.copyWith(
                    fontSize: 13,
                    color: AppColors.muted,
                  ),
                ),
                Text(
                  maskedPhone,
                  style: AppTypography.bodyLarge.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
          Text(
            'Đã xác minh',
            style: AppTypography.bodyMedium.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.success,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Hộp cảnh báo: nền warningLight + viền warning.
class WarningBox extends StatelessWidget {
  const WarningBox({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('warning-box'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.warningLight,
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      border: Border.all(color: AppColors.warning, width: 1.5),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.warning_amber_rounded,
          color: AppColors.warning,
          size: 24,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: AppTypography.bodyMedium.copyWith(
              fontSize: 14,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Ghi chú nguy hiểm: nền errorLight, chữ error.
class DangerNote extends StatelessWidget {
  const DangerNote({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('danger-note'),
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: const BoxDecoration(
      color: AppColors.errorLight,
      borderRadius: BorderRadius.all(Radius.circular(12)),
    ),
    child: Text(
      text,
      style: AppTypography.bodyMedium.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: AppColors.error,
      ),
    ),
  );
}

/// Khóa đổi SĐT vì sai PIN quá nhiều: đếm ngược tới [retryAt].
class PinLockedBlock extends StatelessWidget {
  const PinLockedBlock({
    required this.retryAt,
    required this.nowUtc,
    required this.onElapsed,
    super.key,
  });

  final DateTime retryAt;
  final DateTime Function() nowUtc;
  final VoidCallback onElapsed;

  @override
  Widget build(BuildContext context) => CountdownBuilder(
    until: retryAt,
    nowUtc: nowUtc,
    onDone: onElapsed,
    builder: (_, remaining) => Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: const BoxDecoration(
          color: AppColors.errorLight,
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        child: Text(
          'Bạn nhập sai PIN quá ${PinPolicy.maxAttempts} lần. '
          'Thử lại sau ${formatMmSs(remaining)}',
          key: const ValueKey('pin-locked-text'),
          style: AppTypography.bodyMedium.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.error,
          ),
        ),
      ),
    ),
  );
}

/// Một dòng lỗi 13sp màu error (có vùng đọc cho TalkBack).
class FlowErrorLine extends StatelessWidget {
  const FlowErrorLine(this.text, {super.key});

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

/// Nút chữ 48 dp dùng cho các liên kết phụ của hai màn này.
class FlowLink extends StatelessWidget {
  const FlowLink(this.label, {required this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: AppColors.primaryHover,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    child: Text(
      label,
      style: AppTypography.labelLarge.copyWith(
        color: onPressed == null ? AppColors.faint : AppColors.primaryHover,
      ),
    ),
  );
}
