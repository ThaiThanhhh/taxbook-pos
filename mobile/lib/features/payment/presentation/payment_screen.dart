import 'dart:convert';
import 'dart:typed_data';

import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/widgets/app_button.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/payment/domain/cash_change.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:go_router/go_router.dart';

/// Màn thanh toán (F09 + F10): chọn Tiền mặt hoặc Chuyển khoản.
///
/// Nhận [CheckoutRequest] qua `GoRouterState.extra`. Thiếu extra →
/// [ErrorState] 'Không có số tiền', không crash.
///
/// `paidAt` lấy từ [clockProvider], không gọi `DateTime.now()` trực tiếp.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({this.request, super.key});

  final CheckoutRequest? request;

  static const String noAmountMessage = 'Không có số tiền';
  static const String confirmLabel = 'Đã nhận tiền';
  static const String tenderLabel = 'Khách đưa';
  static const String dueLabel = 'Phải thu';
  static const String changeLabel = 'Tiền thối';
  static const String shortPrefix = 'Còn thiếu';
  static const String noAccountMessage =
      'Chưa có ảnh QR ngân hàng. Vào Tùy chỉnh để tải ảnh QR của chủ hộ.';
  static const String qrHint =
      'Khách quét ảnh QR của quán. Khi tiền về, bấm Đã nhận tiền.';

  static const Key tenderFieldKey = ValueKey('payment-tender-field');
  static const Key confirmButtonKey = ValueKey('payment-confirm-btn');
  static const Key changeRowKey = ValueKey('payment-change-row');
  static const Key shortRowKey = ValueKey('payment-short-row');
  static const Key qrViewKey = ValueKey('payment-qr-view');
  static const Key noAccountKey = ValueKey('payment-no-account');
  static const Key tabCashKey = ValueKey('payment-tab-cash');
  static const Key tabQrKey = ValueKey('payment-tab-qr');

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

enum _PayMethod { cash, bankQr }

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  final TextEditingController _tenderController = TextEditingController();

  _PayMethod _method = _PayMethod.cash;

  /// null khi ô trống (người dùng chưa gõ), không ngầm đổi thành 0.
  int? _tenderVnd;
  bool _confirming = false;

  @override
  void dispose() {
    _tenderController.dispose();
    super.dispose();
  }

  Future<void> _confirm({
    required String method,
    required int tenderVnd,
    required int changeVnd,
  }) async {
    if (_confirming) return;
    setState(() => _confirming = true);

    // paidAt lấy từ Clock được tiêm, không gọi DateTime.now() trực tiếp.
    final clock = ref.read(clockProvider);
    final paidAt = clock.nowUtc();

    final result = PaymentResult(
      method: method,
      tenderVnd: tenderVnd,
      changeVnd: changeVnd,
      paidAt: paidAt,
    );

    if (mounted) {
      Navigator.of(context).pop(result);
    }
    // Không cần reset _confirming: màn này đã pop ra khỏi stack.
  }

  @override
  Widget build(BuildContext context) {
    final req = widget.request;

    if (req == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Thanh toán')),
        body: ErrorState(
          message: PaymentScreen.noAmountMessage,
          onRetry: () => context.pop(),
          retryLabel: 'Quay lại',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Thanh toán')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.padding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Phải thu
              Row(
                children: [
                  const Text(
                    PaymentScreen.dueLabel,
                    style: AppTypography.bodyLarge,
                  ),
                  const SizedBox(width: AppSpacing.padding),
                  Expanded(
                    child: MoneyText(
                      req.totalVnd,
                      style: AppTypography.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.padding),

              // Chọn phương thức
              _MethodSelector(
                selected: _method,
                onChanged: (m) => setState(() => _method = m),
              ),
              const SizedBox(height: AppSpacing.padding),

              // Nội dung theo method
              if (_method == _PayMethod.cash)
                _CashPanel(
                  dueVnd: req.totalVnd,
                  tenderController: _tenderController,
                  tenderVnd: _tenderVnd,
                  confirming: _confirming,
                  onTenderChanged: (vnd) => setState(() => _tenderVnd = vnd),
                  onConfirm: (quote) => _confirm(
                    method: 'cash',
                    tenderVnd: _tenderVnd!,
                    changeVnd: quote.changeVnd,
                  ),
                )
              else
                _QrPanel(
                  dueVnd: req.totalVnd,
                  confirming: _confirming,
                  onConfirm: () => _confirm(
                    method: 'bank_qr',
                    tenderVnd: req.totalVnd,
                    changeVnd: 0,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Chọn phương thức ─────────────────────────────────────────────────────────

class _MethodSelector extends StatelessWidget {
  const _MethodSelector({required this.selected, required this.onChanged});

  final _PayMethod selected;
  final ValueChanged<_PayMethod> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _MethodTab(
            key: PaymentScreen.tabCashKey,
            label: 'Tiền mặt',
            icon: Icons.payments_outlined,
            selected: selected == _PayMethod.cash,
            onTap: () => onChanged(_PayMethod.cash),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _MethodTab(
            key: PaymentScreen.tabQrKey,
            label: 'Chuyển khoản',
            icon: Icons.qr_code_outlined,
            selected: selected == _PayMethod.bankQr,
            onTap: () => onChanged(_PayMethod.bankQr),
          ),
        ),
      ],
    );
  }
}

class _MethodTab extends StatelessWidget {
  const _MethodTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : AppColors.textSecondary;
    final border = selected
        ? const Border(bottom: BorderSide(color: AppColors.primary, width: 2))
        : const Border(bottom: BorderSide(color: AppColors.border));
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTapTarget),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: border),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: AppSpacing.icon),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                style: AppTypography.bodyLarge.copyWith(color: color),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Tab Tiền mặt ─────────────────────────────────────────────────────────────

class _CashPanel extends StatelessWidget {
  const _CashPanel({
    required this.dueVnd,
    required this.tenderController,
    required this.tenderVnd,
    required this.confirming,
    required this.onTenderChanged,
    required this.onConfirm,
  });

  final int dueVnd;
  final TextEditingController tenderController;
  final int? tenderVnd;
  final bool confirming;
  final ValueChanged<int?> onTenderChanged;
  final void Function(CashQuote quote) onConfirm;

  CashQuote? get _quote {
    final tender = tenderVnd;
    if (tender == null) return null;
    return cashChange(dueVnd: dueVnd, tenderVnd: tender);
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    final canConfirm = quote?.canConfirm ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(
          key: PaymentScreen.tenderFieldKey,
          controller: tenderController,
          label: PaymentScreen.tenderLabel,
          kind: AppTextFieldKind.money,
          onMoneyChanged: onTenderChanged,
        ),
        const SizedBox(height: AppSpacing.padding),

        _QuoteRow(
          key: quote?.canConfirm == true
              ? PaymentScreen.changeRowKey
              : PaymentScreen.shortRowKey,
          quote: quote,
        ),

        const SizedBox(height: 24),

        PrimaryButton(
          key: PaymentScreen.confirmButtonKey,
          label: PaymentScreen.confirmLabel,
          size: AppButtonSize.large,
          isLoading: confirming,
          onPressed: canConfirm && !confirming ? () => onConfirm(quote!) : null,
        ),
      ],
    );
  }
}

// ── Tab Chuyển khoản ─────────────────────────────────────────────────────────

class _QrPanel extends ConsumerWidget {
  const _QrPanel({
    required this.dueVnd,
    required this.confirming,
    required this.onConfirm,
  });

  final int dueVnd;
  final bool confirming;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(bankSettingsProvider);

    return settingsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => const Center(
        child: Text(
          PaymentScreen.noAccountMessage,
          style: AppTypography.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ),
      data: (settings) {
        final bytes = _decodeQr(settings.qrImageBase64);
        if (bytes == null) {
          return const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: AppSpacing.padding),
              Text(
                PaymentScreen.noAccountMessage,
                key: PaymentScreen.noAccountKey,
                style: AppTypography.bodyLarge,
                textAlign: TextAlign.center,
              ),
              SizedBox(height: 24),
              PrimaryButton(
                key: PaymentScreen.confirmButtonKey,
                label: PaymentScreen.confirmLabel,
                size: AppButtonSize.large,
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text(
                  PaymentScreen.dueLabel,
                  style: AppTypography.bodyLarge,
                ),
                const SizedBox(width: AppSpacing.padding),
                Expanded(
                  child: MoneyText(dueVnd, style: AppTypography.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.padding),
            Center(
              child: Container(
                key: PaymentScreen.qrViewKey,
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppSpacing.radius),
                  ),
                  border: Border.all(color: AppColors.line),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.radius - 2),
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.padding / 2),
            Text(
              sandboxSalesRequested
                  ? 'Khai báo chuyển khoản cho đơn. Ứng dụng không xác minh tiền đã về.'
                  : PaymentScreen.qrHint,
              style: AppTypography.bodyLarge.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              key: PaymentScreen.confirmButtonKey,
              label: sandboxSalesRequested
                  ? 'Lưu khai báo QR'
                  : PaymentScreen.confirmLabel,
              size: AppButtonSize.large,
              isLoading: confirming,
              onPressed: confirming ? null : onConfirm,
            ),
          ],
        );
      },
    );
  }

  /// Ảnh QR chủ hộ đã tải. Null khi chưa có hoặc không giải mã được.
  Uint8List? _decodeQr(String qrImageBase64) {
    if (qrImageBase64.trim().isEmpty) return null;
    try {
      final bytes = base64Decode(qrImageBase64);
      if (bytes.isEmpty) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }
}

// ── Tiền thối / Còn thiếu ────────────────────────────────────────────────────

class _QuoteRow extends StatelessWidget {
  const _QuoteRow({required this.quote, super.key});

  final CashQuote? quote;

  @override
  Widget build(BuildContext context) {
    final q = quote;
    if (q == null) return const SizedBox.shrink();

    if (q.canConfirm) {
      return Row(
        children: [
          const Text(PaymentScreen.changeLabel, style: AppTypography.bodyLarge),
          const SizedBox(width: AppSpacing.padding),
          Expanded(child: MoneyText(q.changeVnd)),
        ],
      );
    }

    final shortText =
        '${PaymentScreen.shortPrefix} ${MoneyFormat.format(q.shortVnd)}';
    return Row(
      children: [
        Expanded(
          child: Text(
            shortText,
            style: AppTypography.bodyLarge.copyWith(color: AppColors.error),
          ),
        ),
      ],
    );
  }
}
