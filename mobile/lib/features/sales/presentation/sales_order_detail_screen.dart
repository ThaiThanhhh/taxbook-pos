import 'dart:async';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/order_detail_dao.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/core/widgets/outline_button.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_list_provider.dart';
import 'package:dt13_pos/features/sales/data/cancel_order_provider.dart';
import 'package:dt13_pos/features/invoice/presentation/sandbox_invoice_status_provider.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes_provider.dart';
import 'package:dt13_pos/features/sales/presentation/cancel_order_dialog.dart';
import 'package:dt13_pos/features/sales/presentation/order_detail_provider.dart';
import 'package:dt13_pos/features/sales/presentation/order_history_provider.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/sync_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

class SalesOrderDetailScreen extends ConsumerStatefulWidget {
  const SalesOrderDetailScreen({required this.orderId, super.key});

  final String orderId;

  @override
  ConsumerState<SalesOrderDetailScreen> createState() =>
      _SalesOrderDetailScreenState();
}

class _SalesOrderDetailScreenState
    extends ConsumerState<SalesOrderDetailScreen> {
  bool _queuing = false;

  Future<void> _queueRetry() async {
    if (_queuing) return;
    setState(() => _queuing = true);
    try {
      await ref.read(queueOrderRetryProvider)(widget.orderId);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa xếp được đơn để gửi lại. Thử lại nhé.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _queuing = false);
    }
  }

  Future<void> _openCancel(SavedOrderDetail detail) async {
    final cancelled = await CancelOrderDialog.show(
      context,
      orderId: widget.orderId,
      tempNumber: detail.order.tempNumber,
      totalVnd: detail.order.totalVnd,
      itemCount: detail.items.length,
    );
    if (!mounted || cancelled != true) return;
    ref.invalidate(orderDetailProvider(widget.orderId));
    if (sandboxSalesRequested) {
      ref.invalidate(sandboxCancelEligibleProvider(widget.orderId));
      ref.invalidate(sandboxOrderInvoiceProvider(widget.orderId));
      ref.invalidate(sandboxStockProvider);
      ref.invalidate(dailyProfitProvider);
      ref.invalidate(topProductsProvider);
      ref.invalidate(ledgerPageProvider);
      ref.invalidate(invoiceListProvider);
      ref.invalidate(orderHistoryPageProvider);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(CancelOrderDialog.successMessage)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = orderDetailProvider(widget.orderId);
    final detail = ref.watch(provider);
    final cancelledLocally = ref.watch(
      locallyCancelledOrdersProvider.select(
        (ids) => ids.contains(widget.orderId),
      ),
    );
    void reload() => ref.invalidate(provider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chi tiết đơn'),
        leading: Navigator.canPop(context) || GoRouter.maybeOf(context) == null
            ? null
            : BackButton(onPressed: () => context.go(AppRoutes.history)),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SyncBanner(),
            Expanded(
              child: detail.when(
                skipLoadingOnRefresh: false,
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Đang tải đơn',
                  ),
                ),
                error: (_, _) => SingleChildScrollView(
                  child: ErrorState(
                    message: 'Không đọc được đơn đã lưu trên máy.',
                    onRetry: reload,
                  ),
                ),
                data: (value) => value == null
                    ? SingleChildScrollView(
                        child: ErrorState(
                          title: 'Không thấy đơn',
                          message: 'Đơn này không có trên máy.',
                          onRetry: reload,
                        ),
                      )
                    : _DetailBody(
                        detail: value,
                        queuing: _queuing,
                        online: ref.watch(networkOnlineProvider).value ?? false,
                        onRetry: _queueRetry,
                        showCancel: !cancelledLocally &&
                            !value.order.isCancelled &&
                            (sandboxSalesRequested
                                ? ref.watch(networkOnlineProvider).value == true &&
                                    value.order.outboxState == OutboxState.done &&
                                    ref.watch(sandboxCancelEligibleProvider(widget.orderId)).value == true
                                : ref.watch(appEnvProvider).useFakeSync &&
                                    value.invoiceStatus == null),
                        onCancel: () => unawaited(_openCancel(value)),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailBody extends StatelessWidget {
  const _DetailBody({
    required this.detail,
    required this.queuing,
    required this.online,
    required this.onRetry,
    required this.showCancel,
    required this.onCancel,
  });

  final SavedOrderDetail detail;
  final bool queuing;
  final bool online;
  final VoidCallback onRetry;
  final bool showCancel;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final order = detail.order;
    final state = order.outboxState;
    final canRetry =
        state == OutboxState.failedRetryable ||
        (!sandboxSalesRequested && state == OutboxState.failedPermanent);
    final payment = switch (detail.paymentMethod) {
      PaymentMethod.cash => 'Tiền mặt',
      PaymentMethod.bankQr => 'Chuyển khoản',
      null => null,
    };
    final note = detail.note;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.padding),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(order.tempNumber, style: AppTypography.titleMedium),
              Text(
                vnCalendarDayLabel(order.createdAtUtc),
                style: AppTypography.bodyLarge,
              ),
              if (payment != null)
                Text(payment, style: AppTypography.bodyLarge),
              if (note != null && note.trim().isNotEmpty)
                Text('Ghi chú: $note', style: AppTypography.bodyLarge),
              if (detail.discountVnd > 0)
                _Amount(label: 'Giảm giá đơn', amount: detail.discountVnd),
              _Amount(label: 'Tổng tiền', amount: order.totalVnd),
              const Text(
                'Đơn đã lưu, không sửa trên máy.',
                style: AppTypography.bodyLarge,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.padding),
        _InvoiceBlock(detail: detail, online: online),
        const SizedBox(height: AppSpacing.padding),
        if (detail.order.isCancelled) ...[
          _CancelBlock(detail: detail),
          const SizedBox(height: AppSpacing.padding),
        ],
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Dòng thời gian', style: AppTypography.titleSmall),
              Text(
                'Đã lưu lúc ${vnTimeLabel(order.createdAtUtc)}',
                style: AppTypography.bodyLarge,
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  _statusLabel(state, detail.lastErrorCode),
                  style: AppTypography.bodyLarge,
                ),
              ),
              if (canRetry) ...[
                const SizedBox(height: AppSpacing.padding / 2),
                OutlineButton(
                  label: 'Gửi lại',
                  onPressed: onRetry,
                  isLoading: queuing,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.padding),
        const Text('Món đã bán', style: AppTypography.titleSmall),
        if (detail.items.isEmpty)
          const EmptyState(title: 'Đơn không có món', icon: Icons.receipt_long),
        for (final item in detail.items)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.padding / 2),
            child: _ItemCard(item: item),
          ),
        if (showCancel) ...[
          const SizedBox(height: AppSpacing.padding),
          SizedBox(
            height: AppSpacing.buttonHeight,
            width: double.infinity,
            child: OutlinedButton(
              key: const ValueKey('order-cancel'),
              onPressed: onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.error,
                side: const BorderSide(color: AppColors.error),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radius),
                ),
                textStyle: AppTypography.button.copyWith(
                  color: AppColors.error,
                ),
              ),
              child: const Text('Hủy đơn'),
            ),
          ),
        ],
      ],
    );
  }

  static String _statusLabel(
    OutboxState? state,
    String? errorCode,
  ) => switch (state) {
    OutboxState.pending => 'Đang chờ gửi',
    OutboxState.sending => 'Đang gửi',
    OutboxState.done => 'Đã gửi',
    OutboxState.failedRetryable =>
      'Chưa gửi được. Máy sẽ tự gửi lại khi có mạng.',
    OutboxState.failedPermanent when sandboxSalesRequested =>
      errorCode?.startsWith('PENDING_REVIEW:') == true
          ? 'Đơn chờ đối soát (${errorCode!.split(':').last}). Chưa ghi nhận doanh thu.'
          : 'Máy chủ từ chối đơn (${errorCode ?? 'REJECTED'}).',
    OutboxState.failedPermanent =>
      'Không gửi được. Bấm Gửi lại hoặc xem mã lỗi.'
          '${errorCode == null || errorCode.isEmpty ? '' : ' ($errorCode)'}',
    null => 'Chưa có thông tin gửi đơn.',
  };
}

/// Khối hóa đơn trên chi tiết đơn. Chỉ hiện dữ liệu đã lưu.
///
/// Sandbox resolves the accepted server ID; local/fake orders never query it.
class _InvoiceBlock extends ConsumerWidget {
  const _InvoiceBlock({required this.detail, required this.online});

  static const String missingLabel =
      'Chưa có hóa đơn. Máy sẽ hỏi lại khi có mạng.';
  static const String offlineLabel = 'Chưa có mạng, chưa hỏi được';

  final SavedOrderDetail detail;
  final bool online;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (sandboxSalesRequested && detail.order.outboxState == OutboxState.done) {
      final provider = sandboxOrderInvoiceProvider(detail.order.id);
      final state = ref.watch(provider);
      return AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Hóa đơn sandbox', style: AppTypography.titleSmall),
            state.when(
              loading: () => const Text('Đang đọc trạng thái máy chủ.'),
              error: (_, _) => OutlineButton(
                label: 'Chưa đọc được hóa đơn. Thử lại',
                onPressed: () => ref.invalidate(provider),
              ),
              data: (invoice) {
                final id = invoice?.invoiceId;
                if (id != null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(invoice!.code!),
                      MoneyText(invoice.totalVnd!),
                      OutlineButton(
                        label: 'Xem hóa đơn sandbox',
                        onPressed: () =>
                            context.push(AppRoutes.invoiceDetailLocation(id)),
                      ),
                    ],
                  );
                }
                return Text(switch (invoice?.status) {
                  'PENDING' || 'PROCESSING' || 'RETRY' => 'Đang chờ phát hành.',
                  'FAILED' => 'Phát hành thất bại.',
                  'SUPPRESSED' => 'Yêu cầu phát hành đã dừng.',
                  'RECONCILIATION_REQUIRED' => 'Kết quả chưa rõ, cần đối soát.',
                  _ => 'Chưa có yêu cầu phát hành.',
                });
              },
            ),
          ],
        ),
      );
    }
    final code = detail.invoiceCode;
    final url = detail.lookupUrl;
    final visibleCode = code != null && code.isNotEmpty ? code : null;
    final qrUrl = url != null && url.startsWith('https://') ? url : null;
    final nothingStored =
        detail.invoiceStatus == null && code == null && url == null;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Hóa đơn', style: AppTypography.titleSmall),
          if (nothingStored)
            const Text(missingLabel, style: AppTypography.bodyLarge),
          if (visibleCode != null)
            Text(visibleCode, style: AppTypography.bodyLarge),
          if (qrUrl != null) ...[
            const SizedBox(height: AppSpacing.padding / 2),
            Center(child: InvoiceLookupQr(url: qrUrl)),
          ],
          if (!online) ...[
            const SizedBox(height: AppSpacing.padding / 2),
            const OutlineButton(label: offlineLabel, onPressed: null),
          ],
        ],
      ),
    );
  }
}

/// QR của đúng URL https đã lưu. Không đổi chuỗi trước khi vẽ.
class InvoiceLookupQr extends StatelessWidget {
  const InvoiceLookupQr({required this.url, super.key});

  final String url;

  @override
  Widget build(BuildContext context) {
    return QrImageView(
      data: url,
      version: QrVersions.auto,
      size: 180,
      semanticsLabel: 'Mã QR tra hóa đơn',
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item});

  final SavedOrderItem item;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.nameSnapshot, style: AppTypography.titleSmall),
        Text('Số lượng: ${item.quantity}', style: AppTypography.bodyLarge),
        _Amount(label: 'Giá mỗi món', amount: item.unitPriceVnd),
        if (item.lineDiscountVnd > 0)
          _Amount(label: 'Giảm giá món', amount: item.lineDiscountVnd),
        _Amount(label: 'Thành tiền', amount: item.lineTotalVnd),
      ],
    ),
  );
}

class _Amount extends StatelessWidget {
  const _Amount({required this.label, required this.amount});

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label, style: AppTypography.bodyLarge)),
      const SizedBox(width: AppSpacing.padding / 2),
      Flexible(child: MoneyText(amount)),
    ],
  );
}

/// Khối lý do hủy trong chi tiết đơn. Chỉ hiện khi đơn đã hủy.
class _CancelBlock extends StatelessWidget {
  const _CancelBlock({required this.detail});

  final SavedOrderDetail detail;

  @override
  Widget build(BuildContext context) {
    final entry = detail.order;
    final reason = entry.cancelReason;
    final note = detail.cancelNote;
    final at = entry.cancelledAt;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.cancel_outlined,
                size: 18,
                color: AppColors.error,
              ),
              const SizedBox(width: 6),
              Text(
                'Đơn đã hủy',
                style: AppTypography.titleSmall.copyWith(
                  color: AppColors.error,
                ),
              ),
            ],
          ),
          if (reason != null) ...[
            const SizedBox(height: 4),
            Text('Lý do: ${reason.label}', style: AppTypography.bodyLarge),
          ],
          if (note != null && note.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text('Ghi chú: $note', style: AppTypography.bodyLarge),
          ],
          if (at != null) ...[
            const SizedBox(height: 2),
            Text(
              'Hủy lúc ${vnTimeLabel(at)}',
              style: AppTypography.bodyLarge.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
