import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/countdown_chip.dart';
import 'package:flutter/material.dart';

/// Bộ đếm lần thử: [OtpPolicy.maxAttempts] chấm, đã dùng = error, còn = line.
class OtpAttemptDots extends StatelessWidget {
  const OtpAttemptDots({required this.used, super.key});

  final int used;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < OtpPolicy.maxAttempts; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        _Dot(key: ValueKey('attempt-dot-$i'), used: i < used),
      ],
    ],
  );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.used, super.key});

  final bool used;

  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 12,
    decoration: BoxDecoration(
      color: used ? AppColors.error : AppColors.line,
      shape: BoxShape.circle,
    ),
  );
}

/// Khối "sai mã": icon + "Mã không đúng" 16sp semibold error, dòng phụ muted,
/// 3 chấm đếm lần thử.
class OtpWrongBlock extends StatelessWidget {
  const OtpWrongBlock({required this.attemptsLeft, super.key});

  final int attemptsLeft;

  @override
  Widget build(BuildContext context) {
    final sub = attemptsLeft > 0
        ? 'Bạn còn $attemptsLeft lần thử'
        : 'Bạn đã dùng hết số lần thử';
    return Semantics(
      liveRegion: true,
      label: 'Mã không đúng. $sub',
      excludeSemantics: true,
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.error,
            size: 24,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mã không đúng',
                  style: AppTypography.bodyLarge.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.error,
                  ),
                ),
                Text(
                  sub,
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          OtpAttemptDots(used: OtpPolicy.maxAttempts - attemptsLeft),
        ],
      ),
    );
  }
}

/// Khối "bị khóa tạm": khung warningLight + viền warning, đếm ngược từ
/// [retryAt] (UTC). Hết giờ thì gọi [onElapsed].
class OtpLockedBlock extends StatelessWidget {
  const OtpLockedBlock({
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
    builder: (_, remaining) {
      final text =
          'Bạn nhập sai quá ${OtpPolicy.maxAttempts} lần. '
          'Thử lại sau ${formatMmSs(remaining)}';
      return Semantics(
        liveRegion: true,
        label: text,
        excludeSemantics: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.warningLight,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            border: Border.all(color: AppColors.warning),
          ),
          child: Text(
            text,
            key: const ValueKey('locked-text'),
            style: AppTypography.bodyLarge.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.warning,
            ),
          ),
        ),
      );
    },
  );
}

/// Khối "mã hết hạn": chữ warning + nút primary "Gửi mã mới".
class OtpExpiredBlock extends StatelessWidget {
  const OtpExpiredBlock({required this.onResend, this.busy = false, super.key});

  final VoidCallback? onResend;
  final bool busy;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        liveRegion: true,
        child: Text(
          'Mã đã hết hạn',
          style: AppTypography.bodyLarge.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.warning,
          ),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const ValueKey('expired-resend'),
          onPressed: busy ? null : onResend,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            minimumSize: const Size(0, 52),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
          child: busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppColors.onPrimary,
                  ),
                )
              : Text(
                  'Gửi mã mới',
                  style: AppTypography.labelLarge.copyWith(
                    color: AppColors.onPrimary,
                  ),
                ),
        ),
      ),
    ],
  );
}

/// Thẻ chọn cách nhận mã: cao ≥ 56 (vùng chạm ≥ 48), chữ 16sp.
class OtpResendCard extends StatelessWidget {
  const OtpResendCard({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = true,
    super.key,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  /// Thẻ chính: viền primary, chữ primary. Thẻ phụ: viền line, chữ ink.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = !enabled
        ? AppColors.faint
        : primary
        ? AppColors.primary
        : AppColors.ink;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          side: BorderSide(
            color: primary && enabled ? AppColors.primary : AppColors.line,
            width: primary && enabled ? 2 : 1.5,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Icon(icon, color: fg),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: AppTypography.bodyLarge.copyWith(
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
