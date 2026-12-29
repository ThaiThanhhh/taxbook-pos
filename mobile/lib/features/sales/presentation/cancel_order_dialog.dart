import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/sales/data/cancel_order_provider.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// M-36 · Dialog xác nhận hủy đơn (F20).
///
/// Trả `true` khi hủy thành công; `false`/`null` khi giữ đơn hoặc đóng.
class CancelOrderDialog extends ConsumerStatefulWidget {
  const CancelOrderDialog({
    required this.orderId,
    required this.tempNumber,
    required this.totalVnd,
    required this.itemCount,
    super.key,
  });

  final String orderId;
  final String tempNumber;
  final int totalVnd;
  final int itemCount;

  static const String title = 'Xác nhận hủy đơn';
  static const String reasonLabel = 'Lý do hủy *';
  static const String noteHint = 'Nhập ghi chú…';
  static const String keepLabel = 'Giữ đơn';
  static const String confirmLabel = 'Xác nhận hủy';
  static const String footnote = 'Đơn đã hủy không khôi phục được';
  static const String periodLockedMessage =
      'Kỳ thuế đã khóa, không hủy được đơn này.';
  static const String notFoundMessage = 'Không tìm thấy đơn trên máy chủ.';
  static const String genericErrorMessage =
      'Chưa hủy được đơn. Thử lại khi có mạng.';
  static const String successMessage = 'Đã hủy đơn.';

  /// Phụ đề `TT-0012 · 105.000đ · 3 món`.
  static String subtitle({
    required String tempNumber,
    required int totalVnd,
    required int itemCount,
  }) => '$tempNumber · ${MoneyFormat.group(totalVnd)}đ · $itemCount món';

  static String errorMessageFor(String? code) => switch (code) {
    CancelOrderResult.periodLocked => periodLockedMessage,
    CancelOrderResult.notFound => notFoundMessage,
    CancelOrderResult.invoiceConflict =>
      'Hóa đơn đã được xử lý hoặc cần đối soát. Không thể hủy đơn.',
    CancelOrderResult.notEligible => 'Đơn không còn đủ điều kiện hủy.',
    CancelOrderResult.idempotencyConflict || CancelOrderResult.conflict =>
      'Máy chủ từ chối hủy do xung đột. Kiểm tra lại trạng thái đơn.',
    CancelOrderResult.invalidReason =>
      'Lý do và ghi chú không được vượt quá 500 ký tự.',
    CancelOrderResult.unconfirmed =>
      'Chưa xác nhận được kết quả hủy. Hãy thử lại với cùng lý do và ghi chú.',
    _ => genericErrorMessage,
  };

  /// Hiện dialog; `true` = đã hủy thành công.
  static Future<bool?> show(
    BuildContext context, {
    required String orderId,
    required String tempNumber,
    required int totalVnd,
    required int itemCount,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: AppColors.ink.withValues(alpha: 0.45),
      builder: (ctx) => CancelOrderDialog(
        orderId: orderId,
        tempNumber: tempNumber,
        totalVnd: totalVnd,
        itemCount: itemCount,
      ),
    );
  }

  @override
  ConsumerState<CancelOrderDialog> createState() => _CancelOrderDialogState();
}

class _CancelOrderDialogState extends ConsumerState<CancelOrderDialog> {
  CancelReason _reason = CancelReason.mistake;
  final _note = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final note = _note.text.trim();
    final repository = ref.read(cancelOrderRepositoryProvider);
    final markCancelled = ref.read(markOrderCancelledProvider);
    try {
      final result = await repository.cancel(
        orderId: widget.orderId,
        reason: _reason,
        note: note.isEmpty ? null : note,
      );
      if (!mounted ||
          !identical(ref.read(cancelOrderRepositoryProvider), repository)) {
        return;
      }
      if (result.success) {
        // Ghi vào DB local để lịch sử / chi tiết tự cập nhật qua stream.
        await markCancelled(
          orderId: widget.orderId,
          reason: _reason,
          note: note.isEmpty ? null : note,
        );
        if (!mounted ||
            !identical(ref.read(cancelOrderRepositoryProvider), repository)) {
          return;
        }
        ref.read(locallyCancelledOrdersProvider.notifier).mark(widget.orderId);
        Navigator.of(context).pop(true);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(CancelOrderDialog.errorMessageFor(result.errorCode)),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(CancelOrderDialog.genericErrorMessage)),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitle = CancelOrderDialog.subtitle(
      tempNumber: widget.tempNumber,
      totalVnd: widget.totalVnd,
      itemCount: widget.itemCount,
    );

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                CancelOrderDialog.title,
                textAlign: TextAlign.center,
                style: AppTypography.titleSmall.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: AppTypography.labelSmall.copyWith(
                  fontSize: 10.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.line),
              const SizedBox(height: 12),
              Text(
                CancelOrderDialog.reasonLabel,
                style: AppTypography.labelLarge.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 4),
              for (final reason in CancelReason.values)
                _ReasonTile(
                  key: ValueKey('reason-${reason.name}'),
                  reason: reason,
                  selected: _reason == reason,
                  enabled: !_submitting,
                  onTap: () => setState(() => _reason = reason),
                ),
              const SizedBox(height: 8),
              AppTextField(
                controller: _note,
                hint: CancelOrderDialog.noteHint,
                enabled: !_submitting,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: OutlinedButton(
                        key: const ValueKey('cancel-keep'),
                        onPressed: _submitting
                            ? null
                            : () => Navigator.of(context).pop(false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.ink,
                          backgroundColor: AppColors.bg,
                          disabledForegroundColor: AppColors.onDisabled,
                          side: const BorderSide(color: AppColors.line),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: AppTypography.labelLarge.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: const Text(CancelOrderDialog.keepLabel),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: FilledButton(
                        key: const ValueKey('cancel-confirm'),
                        onPressed: _submitting ? null : _confirm,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.error,
                          foregroundColor: AppColors.onError,
                          disabledBackgroundColor: AppColors.disabledBackground,
                          disabledForegroundColor: AppColors.onDisabled,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: AppTypography.labelLarge.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: _submitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: AppColors.onError,
                                ),
                              )
                            : const Text(CancelOrderDialog.confirmLabel),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                CancelOrderDialog.footnote,
                textAlign: TextAlign.center,
                style: AppTypography.labelSmall.copyWith(
                  fontSize: 9.5,
                  color: AppColors.faint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReasonTile extends StatelessWidget {
  const _ReasonTile({
    required this.reason,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final CancelReason reason;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      enabled: enabled,
      label: reason.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.minTapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                _RadioDot(
                  key: ValueKey('radio-${reason.name}'),
                  selected: selected,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    reason.label,
                    style: AppTypography.bodyMedium.copyWith(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Radio custom: selected = primary fill + white inner; unselected = border.
class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected, super.key});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.primary : AppColors.surface,
        border: selected
            ? null
            : Border.all(color: AppColors.primary, width: 1.5),
      ),
      child: selected
          ? Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: AppColors.onPrimary,
                shape: BoxShape.circle,
              ),
            )
          : null,
    );
  }
}
