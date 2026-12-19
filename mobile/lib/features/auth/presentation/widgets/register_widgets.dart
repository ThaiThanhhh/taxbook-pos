import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Đầu trang 2 bước: nút ← (vùng chạm 48), chữ "Bước x/2 · …" và thanh tiến
/// trình. Bước đã/đang làm = primary, chưa làm = line.
class RegisterStepHeader extends StatelessWidget {
  const RegisterStepHeader({
    required this.step,
    required this.onBack,
    this.labels = defaultLabels,
    super.key,
  });

  static const List<String> defaultLabels = [
    'Thông tin',
    'Xác nhận mã',
    'Tạo PIN',
  ];

  /// Tên từng bước; số thanh tiến trình = số tên.
  final List<String> labels;

  /// 1..labels.length.
  final int step;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('register-back'),
              tooltip: 'Quay lại',
              onPressed: onBack,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: const Icon(Icons.arrow_back, color: AppColors.ink),
            ),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Bước $step/${labels.length} · ${labels[step - 1]}',
                  style: AppTypography.bodyMedium.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    key: ValueKey('step-bar-$i'),
                    height: 6,
                    decoration: BoxDecoration(
                      color: i < step ? AppColors.primary : AppColors.line,
                      borderRadius: const BorderRadius.all(Radius.circular(3)),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Nhãn trên (14sp muted semibold) + ô nhập cao ≥ 56, radius 12 + dòng lỗi
/// 13sp error ngay dưới ô (chỗ dành sẵn, không làm nhảy bố cục). Không dùng
/// hộp thoại.
class LabeledField extends StatelessWidget {
  const LabeledField({
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    this.errorText,
    this.errorAction,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.hint,
    this.textInputAction = TextInputAction.next,
    this.fieldKey,
    this.obscureText = false,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final String? errorText;

  /// Nút văn bản cạnh dòng lỗi (vd. "Đăng nhập").
  final Widget? errorAction;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final String? hint;
  final TextInputAction textInputAction;
  final Key? fieldKey;

  /// Che chữ bằng • (nhập PIN). Tắt gợi ý và sửa tự động cho an toàn.
  final bool obscureText;

  OutlineInputBorder _border(Color c, double w) => OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(12)),
    borderSide: BorderSide(color: c, width: w),
  );

  /// Chỗ dành sẵn cho dòng lỗi (4 đệm + 1 dòng 13sp). Luôn chiếm chỗ để khi
  /// lỗi hiện/ẩn các ô bên dưới không bị nhảy.
  static const double errorSlotHeight = 28;

  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.bodyMedium.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 8),
        // Cao tối thiểu 56 (khớp ô SĐT ở M-10a); chữ to thì ô tự cao thêm,
        // không cắt dấu tiếng Việt.
        TextField(
          key: fieldKey,
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          keyboardType: keyboardType,
          textCapitalization: textCapitalization,
          textInputAction: textInputAction,
          inputFormatters: inputFormatters,
          obscureText: obscureText,
          obscuringCharacter: '•',
          enableSuggestions: !obscureText,
          autocorrect: !obscureText,
          textAlignVertical: TextAlignVertical.center,
          style: AppTypography.bodyLarge.copyWith(
            fontSize: 16,
            color: AppColors.ink,
          ),
          cursorColor: AppColors.primary,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: AppTypography.bodyLarge.copyWith(
              fontSize: 16,
              color: AppColors.faint,
            ),
            filled: true,
            fillColor: AppColors.surface,
            isDense: true,
            constraints: const BoxConstraints(
              minHeight: AppSpacing.fieldHeight,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            enabledBorder: hasError
                ? _border(AppColors.error, 2)
                : _border(AppColors.line, 1.5),
            focusedBorder: hasError
                ? _border(AppColors.error, 2)
                : _border(AppColors.primary, 2),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: errorSlotHeight),
          child: Align(
            alignment: Alignment.topLeft,
            child: hasError
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Semantics(
                      liveRegion: true,
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            errorText!,
                            style: AppTypography.bodySmall.copyWith(
                              fontSize: 13,
                              color: AppColors.error,
                            ),
                          ),
                          ?errorAction,
                        ],
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

/// Hộp thông tin primarySoft dưới ô mã số thuế.
class InfoBox extends StatelessWidget {
  const InfoBox({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('info-box'),
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: const BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: BorderRadius.all(Radius.circular(12)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, color: AppColors.primary, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: AppTypography.bodyMedium.copyWith(
              fontSize: 14,
              color: AppColors.primary,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Ô tick điều khoản (vùng chạm 48) + hai cụm in đậm primaryHover, bấm mở
/// trang hỗ trợ M-94.
class TermsRow extends StatefulWidget {
  const TermsRow({
    required this.checked,
    required this.onChanged,
    required this.onOpenTerms,
    super.key,
  });

  final bool checked;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpenTerms;

  @override
  State<TermsRow> createState() => _TermsRowState();
}

class _TermsRowState extends State<TermsRow> {
  late final TapGestureRecognizer _terms = TapGestureRecognizer()
    ..onTap = widget.onOpenTerms;
  late final TapGestureRecognizer _privacy = TapGestureRecognizer()
    ..onTap = widget.onOpenTerms;

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = AppTypography.bodyMedium.copyWith(
      fontSize: 14,
      color: AppColors.ink,
    );
    final bold = base.copyWith(
      fontWeight: FontWeight.w700,
      color: AppColors.primaryHover,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Semantics(
          label: 'Đồng ý điều khoản',
          checked: widget.checked,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Checkbox(
              key: const ValueKey('terms-checkbox'),
              value: widget.checked,
              onChanged: (v) => widget.onChanged(v ?? false),
              activeColor: AppColors.primary,
              side: const BorderSide(color: AppColors.inputBorder, width: 1.5),
              materialTapTargetSize: MaterialTapTargetSize.padded,
            ),
          ),
        ),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  style: base,
                  children: [
                    const TextSpan(text: 'Tôi đồng ý '),
                    TextSpan(
                      text: 'Điều khoản sử dụng',
                      style: bold,
                      recognizer: _terms,
                    ),
                    const TextSpan(text: ' và '),
                    TextSpan(
                      text: 'Chính sách quyền riêng tư',
                      style: bold,
                      recognizer: _privacy,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Nút chính của form: nền warning, chữ trắng 16sp đậm, cao 56, radius 14.
/// Khóa thì nền line + chữ faint (giống phím hành động của bàn phím số).
class RegisterCta extends StatelessWidget {
  const RegisterCta({
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: FilledButton(
        key: const ValueKey('register-cta'),
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: enabled ? AppColors.warning : AppColors.line,
          disabledBackgroundColor: AppColors.line,
          foregroundColor: AppColors.onWarning,
          disabledForegroundColor: AppColors.faint,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
          ),
        ),
        child: loading
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.onWarning,
                ),
              )
            : Text(
                label,
                style: AppTypography.labelLarge.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: enabled ? AppColors.onWarning : AppColors.faint,
                ),
              ),
      ),
    );
  }
}
