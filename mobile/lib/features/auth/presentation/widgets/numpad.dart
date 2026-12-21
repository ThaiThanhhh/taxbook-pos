import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:flutter/material.dart';

/// Bàn phím số tự vẽ 3×4. Phím cao 64, chạm ≥48. Phím dưới-trái là xóa,
/// dưới-phải là hành động chính (→ hoặc ✓).
class Numpad extends StatelessWidget {
  const Numpad({
    required this.onDigit,
    required this.onBackspace,
    required this.onAction,
    required this.actionIcon,
    required this.actionLabel,
    required this.actionEnabled,
    this.actionLoading = false,
    this.enabled = true,
    super.key,
  });

  static const double keyHeight = 64;
  static const double gap = 8;

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final VoidCallback onAction;
  final IconData actionIcon;

  /// Nhãn đọc cho TalkBack, ví dụ "Gửi mã" / "Xác nhận".
  final String actionLabel;

  /// Phím hành động bật khi dữ liệu hợp lệ (và có mạng).
  final bool actionEnabled;

  /// Hiện vòng xoay thay icon và khóa phím hành động.
  final bool actionLoading;

  /// `false` = khóa cả bàn phím (đang gửi / đang kiểm tra).
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    Widget digit(String d) => _NumKey(
      keyValue: 'numpad-$d',
      label: 'Số $d',
      onTap: enabled ? () => onDigit(d) : null,
      child: Text(d, style: _keyStyle(enabled)),
    );

    final canAct = enabled && actionEnabled && !actionLoading;
    final actionBg = actionLoading || canAct
        ? AppColors.warning
        : AppColors.line;
    final actionFg = actionLoading || canAct
        ? AppColors.onWarning
        : AppColors.faint;

    final rows = <List<Widget>>[
      [digit('1'), digit('2'), digit('3')],
      [digit('4'), digit('5'), digit('6')],
      [digit('7'), digit('8'), digit('9')],
      [
        _NumKey(
          keyValue: 'numpad-back',
          label: 'Xóa số cuối',
          onTap: enabled ? onBackspace : null,
          child: Icon(
            Icons.backspace_outlined,
            size: 28,
            color: enabled ? AppColors.ink : AppColors.faint,
          ),
        ),
        digit('0'),
        _NumKey(
          keyValue: 'numpad-action',
          label: actionLabel,
          background: actionBg,
          borderColor: actionBg,
          onTap: canAct ? onAction : null,
          child: actionLoading
              ? SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: actionFg,
                  ),
                )
              : Icon(actionIcon, size: 32, color: actionFg),
        ),
      ],
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.padding,
        0,
        AppSpacing.padding,
        AppSpacing.padding,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) const SizedBox(height: gap),
            Row(
              children: [
                for (var c = 0; c < 3; c++) ...[
                  if (c > 0) const SizedBox(width: gap),
                  Expanded(child: rows[r][c]),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  static TextStyle _keyStyle(bool enabled) => AppTypography.titleLarge.copyWith(
    color: enabled ? AppColors.ink : AppColors.faint,
  );
}

class _NumKey extends StatelessWidget {
  const _NumKey({
    required this.keyValue,
    required this.label,
    required this.onTap,
    required this.child,
    this.background = AppColors.surface,
    this.borderColor = AppColors.line,
  });

  final String keyValue;
  final String label;
  final VoidCallback? onTap;
  final Widget child;
  final Color background;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: Numpad.keyHeight,
        child: Material(
          color: background,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            side: BorderSide(color: borderColor),
          ),
          child: InkWell(
            key: ValueKey(keyValue),
            onTap: onTap,
            splashColor: AppColors.primarySoft,
            highlightColor: AppColors.primarySoft,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
