import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:flutter/material.dart';

/// Ô hiển thị SĐT (chỉ đọc; nhập bằng [Numpad]). Cao 56, radius 12.
/// Viền: line 1.5 → primary 2 khi đang nhập → error 2 khi sai.
class PhoneField extends StatelessWidget {
  const PhoneField({
    required this.digits,
    this.hasError = false,
    this.focused = true,
    this.onTap,
    super.key,
  });

  static const String hint = '090 123 4567';

  final String digits;
  final bool hasError;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (color, width) = hasError
        ? (AppColors.error, 2.0)
        : focused
        ? (AppColors.primary, 2.0)
        : (AppColors.line, 1.5);
    final empty = digits.isEmpty;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        label: 'Số điện thoại',
        value: empty ? 'Chưa nhập' : PhoneValidator.group(digits),
        excludeSemantics: true,
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            border: Border.all(color: color, width: width),
          ),
          child: Row(
            children: [
              const Text('🇻🇳', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 8),
              Text(
                '+84',
                style: AppTypography.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(width: 12),
              Container(width: 1, height: 28, color: AppColors.line),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    if (focused && empty) const _PhoneCursor(),
                    Flexible(
                      child: Text(
                        empty ? hint : PhoneValidator.group(digits),
                        key: const ValueKey('phone-text'),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: AppTypography.titleMedium.copyWith(
                          color: empty ? AppColors.faint : AppColors.ink,
                        ),
                      ),
                    ),
                    if (focused && !empty) const _PhoneCursor(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhoneCursor extends StatelessWidget {
  const _PhoneCursor();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 2,
    height: 24,
    child: ColoredBox(color: AppColors.primary),
  );
}
