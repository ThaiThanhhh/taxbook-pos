import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/invoice/domain/invoice.dart';
import 'package:dt13_pos/features/invoice/domain/invoice_detail.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_detail_provider.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// M-41 · Chi tiết hóa đơn điện tử (F22).
class InvoiceDetailScreen extends ConsumerStatefulWidget {
  const InvoiceDetailScreen({required this.invoiceId, super.key});

  final String invoiceId;

  static const String title = 'Chi tiết hóa đơn';
  static const String errorMessage = 'Không tải được chi tiết hóa đơn.';
  static const String missingMessage = 'Không tìm thấy hóa đơn này.';
  static const String retryLabel = 'Gửi lại hóa đơn';
  static const String periodLockedMessage =
      'Kỳ thuế đã khóa, không gửi lại được hóa đơn này.';
  static const String retryGenericError =
      'Chưa gửi lại được. Thử lại khi có mạng.';
  static const String retrySuccessMessage = 'Đã xếp hóa đơn để gửi lại.';

  static String issuedAtLabel(DateTime instant) =>
      '${vnCalendarDayLabel(instant)} ${vnTimeLabel(instant)}';

  @override
  ConsumerState<InvoiceDetailScreen> createState() =>
      _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends ConsumerState<InvoiceDetailScreen> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final result = await ref
          .read(invoiceDetailRepositoryProvider)
          .retry(widget.invoiceId);
      if (!mounted) return;
      if (result.success) {
        ref.invalidate(invoiceDetailProvider(widget.invoiceId));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(InvoiceDetailScreen.retrySuccessMessage)),
        );
        return;
      }
      final message = result.errorCode == InvoiceRetryResult.periodLocked
          ? InvoiceDetailScreen.periodLockedMessage
          : InvoiceDetailScreen.retryGenericError;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(InvoiceDetailScreen.retryGenericError)),
      );
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _openLookup(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = invoiceDetailProvider(widget.invoiceId);
    final async = ref.watch(provider);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(
          InvoiceDetailScreen.title,
          style: AppTypography.titleSmall.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        leading: BackButton(
          color: AppColors.ink,
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.invoices);
            }
          },
        ),
        actions: [
          if (async.value?.isSandbox != true)
            Padding(
              padding: const EdgeInsets.only(right: 12),
            child: Material(
              color: AppColors.primarySoft,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  // Chia sẻ đầy đủ chờ backend; UI giữ affordance.
                },
                child: const SizedBox(
                  width: 30,
                  height: 30,
                  child: Icon(
                    Icons.share_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: async.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Đang tải hóa đơn',
            ),
          ),
          error: (_, _) => SingleChildScrollView(
            child: ErrorState(
              message: InvoiceDetailScreen.errorMessage,
              onRetry: () => ref.read(provider.notifier).refresh(),
            ),
          ),
          data: (detail) {
            if (detail == null) {
              return SingleChildScrollView(
                child: ErrorState(
                  title: 'Không thấy hóa đơn',
                  message: InvoiceDetailScreen.missingMessage,
                  onRetry: () => ref.read(provider.notifier).refresh(),
                ),
              );
            }
            return _DetailBody(
              detail: detail,
              retrying: _retrying,
              onRetry: () => unawaited(_retry()),
              onOpenLookup: (url) => unawaited(_openLookup(url)),
            );
          },
        ),
      ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.detail,
    required this.retrying,
    required this.onRetry,
    required this.onOpenLookup,
  });

  final InvoiceDetail detail;
  final bool retrying;
  final VoidCallback onRetry;
  final ValueChanged<String> onOpenLookup;

  @override
  Widget build(BuildContext context) {
    final showRetry = detail.invoiceStatus == InvoiceStatuses.error;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const SizedBox(height: 8),
        _StatusBanner(detail: detail),
        if (detail.isSandbox)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(
              'SANDBOX · Hóa đơn mô phỏng, không có giá trị pháp lý.',
            ),
          ),
        const SizedBox(height: 12),
        _InfoCard(detail: detail),
        const SizedBox(height: 12),
        _OrderCard(detail: detail),
        if (!detail.isSandbox && detail.hasLookupUrl) ...[
          const SizedBox(height: 12),
          _QrCard(detail: detail, onOpenLookup: onOpenLookup),
        ],
        const SizedBox(height: 16),
        if (detail.isSandbox)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text('Chưa hỗ trợ tải PDF hoặc chia sẻ hóa đơn SANDBOX.'),
          )
        else
          const _BottomActions(),
        if (showRetry) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: SizedBox(
              height: 50,
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('invoice-retry'),
                onPressed: retrying ? null : onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.actionOrange,
                  foregroundColor: AppColors.onActionOrange,
                  disabledBackgroundColor: AppColors.disabledBackground,
                  disabledForegroundColor: AppColors.onDisabled,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: AppTypography.button.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: retrying
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: AppColors.onActionOrange,
                        ),
                      )
                    : const Text(InvoiceDetailScreen.retryLabel),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.detail});

  final InvoiceDetail detail;

  @override
  Widget build(BuildContext context) {
    final visual = switch (detail.invoiceStatus) {
      InvoiceStatuses.issued => (
        bg: AppColors.successLight,
        fg: AppColors.success,
        icon: Icons.check_circle,
        title: 'Hóa đơn đã phát hành',
      ),
      InvoiceStatuses.error => (
        bg: AppColors.errorLight,
        fg: AppColors.error,
        icon: Icons.error_outline,
        title: 'Hóa đơn gửi lỗi',
      ),
      _ => (
        bg: AppColors.warningLight,
        fg: AppColors.warning,
        icon: Icons.hourglass_top,
        title: 'Hóa đơn chờ phát hành',
      ),
    };

    final tax = detail.taxCode == null || detail.taxCode!.isEmpty
        ? '—'
        : detail.taxCode!;
    final subtitle =
        'Mã CQT: $tax  ·  ${InvoiceDetailScreen.issuedAtLabel(detail.issuedAt)}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        key: ValueKey('status-banner-${detail.invoiceStatus}'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: visual.bg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(visual.icon, size: 36, color: visual.fg),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    visual.title,
                    style: AppTypography.labelLarge.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: visual.fg,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: AppTypography.labelSmall.copyWith(
                      fontSize: 10.5,
                      color: visual.fg,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.detail});

  final InvoiceDetail detail;

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      child: Column(
        children: [
          _KvRow(label: 'Số hóa đơn', value: detail.invoiceNumber ?? '—'),
          _KvRow(label: 'Ký hiệu', value: detail.series ?? '—'),
          _KvRow(
            label: 'Ngày phát hành',
            value: InvoiceDetailScreen.issuedAtLabel(detail.issuedAt),
          ),
          _KvRow(label: 'Người bán', value: detail.sellerName ?? '—'),
          _KvRow(label: 'Nhóm hộ KD', value: _businessGroupLabel(detail.businessGroup)),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.detail});

  final InvoiceDetail detail;

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Chi tiết đơn hàng',
            style: AppTypography.labelLarge.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: AppColors.line),
          for (final item in detail.items) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${item.name.isEmpty ? 'Không có tên mặt hàng' : item.name} x ${item.quantity}',
                      style: AppTypography.bodyMedium.copyWith(
                        fontSize: 11.5,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  Text(
                    '${MoneyFormat.group(item.lineTotalVnd)}đ',
                    style: AppTypography.labelLarge.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const Divider(height: 1, color: AppColors.line),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Text(
                  'Tổng cộng',
                  style: AppTypography.labelLarge.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  '${MoneyFormat.group(detail.totalVnd)}đ',
                  style: AppTypography.labelLarge.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QrCard extends StatelessWidget {
  const _QrCard({required this.detail, required this.onOpenLookup});

  final InvoiceDetail detail;
  final ValueChanged<String> onOpenLookup;

  @override
  Widget build(BuildContext context) {
    final url = detail.lookupUrl!;
    final host = Uri.tryParse(url)?.host ?? 'cqt.gdt.gov.vn';

    return _CardShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Mã QR tra cứu',
            style: AppTypography.labelLarge.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 90,
                height: 90,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: QrImageView(
                  data: url,
                  version: QrVersions.auto,
                  size: 78,
                  backgroundColor: AppColors.surface,
                  semanticsLabel: 'Mã QR tra cứu hóa đơn',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Quét để tra cứu trên cổng thuế',
                      style: AppTypography.labelLarge.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      host,
                      style: AppTypography.labelSmall.copyWith(
                        fontSize: 10,
                        color: AppColors.primary,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 36,
            child: OutlinedButton(
              key: const ValueKey('open-lookup'),
              onPressed: () => onOpenLookup(url),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: AppTypography.labelLarge.copyWith(fontSize: 12),
              ),
              child: const Text('Mở trang tra cứu'),
            ),
          ),
        ],
      ),
    );
  }
}

String _businessGroupLabel(String? code) {
  for (final industry in Industry.values) {
    if (industry.code == code) return industry.label;
  }
  return code ?? '—';
}

class _BottomActions extends StatelessWidget {
  const _BottomActions();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          Expanded(
            child: _SoftOutlineButton(
              key: const ValueKey('invoice-share'),
              icon: Icons.share_outlined,
              label: 'Chia sẻ',
              onPressed: () {},
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _SoftOutlineButton(
              key: const ValueKey('invoice-pdf'),
              icon: Icons.picture_as_pdf_outlined,
              label: 'Tải PDF',
              onPressed: () {},
            ),
          ),
        ],
      ),
    );
  }
}

class _SoftOutlineButton extends StatelessWidget {
  const _SoftOutlineButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18, color: AppColors.primary),
        label: Text(
          label,
          style: AppTypography.labelLarge.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          backgroundColor: AppColors.surface,
          side: const BorderSide(color: AppColors.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  const _CardShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.line),
        ),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: AppTypography.labelSmall.copyWith(
                fontSize: 11,
                color: AppColors.muted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTypography.labelLarge.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
