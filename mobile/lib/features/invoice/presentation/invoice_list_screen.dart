import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/invoice/domain/invoice.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_list_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-40 · Danh sách hóa đơn điện tử (F21).
class InvoiceListScreen extends ConsumerWidget {
  const InvoiceListScreen({super.key});

  static const String title = 'Hóa đơn điện tử';
  static const String emptyTitle = 'Chưa có hóa đơn';
  static const String emptyFilteredTitle = 'Không có hóa đơn phù hợp';
  static const String errorMessage = 'Không tải được danh sách hóa đơn.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(invoiceFilterProvider);
    final list = ref.watch(invoiceListProvider(filter));

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(
          title,
          style: AppTypography.titleSmall.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        automaticallyImplyLeading: false,
        centerTitle: false,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _FilterChipBar(),
            Expanded(
              child: list.when(
                skipLoadingOnReload: false,
                skipLoadingOnRefresh: false,
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Đang tải hóa đơn',
                  ),
                ),
                error: (_, _) => SingleChildScrollView(
                  child: ErrorState(
                    message: errorMessage,
                    onRetry: () =>
                        ref.read(invoiceListProvider(filter).notifier).refresh(),
                  ),
                ),
                data: (invoices) => invoices.isEmpty
                    ? SingleChildScrollView(
                        child: EmptyState(
                          title: filter.status == null
                              ? emptyTitle
                              : emptyFilteredTitle,
                          icon: Icons.receipt_long_outlined,
                        ),
                      )
                    : _InvoiceGroupedList(invoices: invoices),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipBar extends ConsumerWidget {
  const _FilterChipBar();

  static const _chips = <(String label, String? status)>[
    ('Tất cả', null),
    ('Chờ phát hành', InvoiceStatuses.pending),
    ('Đã phát hành', InvoiceStatuses.issued),
    ('Lỗi', InvoiceStatuses.error),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(invoiceFilterProvider).status;
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.padding,
          vertical: 8,
        ),
        itemCount: _chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (label, status) = _chips[index];
          final isOn = selected == status;
          return _FilterChip(
            key: ValueKey('filter-${status ?? 'all'}'),
            label: label,
            selected: isOn,
            onTap: () =>
                ref.read(invoiceFilterProvider.notifier).setStatus(status),
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary : AppColors.surface,
      shape: StadiumBorder(
        side: selected
            ? BorderSide.none
            : const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          child: Text(
            label,
            style: AppTypography.labelSmall.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.onPrimary : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _InvoiceGroupedList extends StatelessWidget {
  const _InvoiceGroupedList({required this.invoices});

  final List<Invoice> invoices;

  @override
  Widget build(BuildContext context) {
    final dayKeys = [
      for (final inv in invoices) vnCalendarDayLabel(inv.issuedAt),
    ];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.padding,
        4,
        AppSpacing.padding,
        AppSpacing.padding,
      ),
      itemCount: invoices.length,
      itemBuilder: (context, index) {
        final inv = invoices[index];
        final day = dayKeys[index];
        final showHeader = index == 0 || dayKeys[index - 1] != day;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeader)
              Padding(
                padding: EdgeInsets.only(
                  top: index == 0 ? 0 : 12,
                  bottom: 8,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    day,
                    style: AppTypography.labelLarge.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _InvoiceRow(
                key: ValueKey(inv.id),
                invoice: inv,
                onTap: () =>
                    context.push(AppRoutes.invoiceDetailLocation(inv.id)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _InvoiceRow extends StatelessWidget {
  const _InvoiceRow({required this.invoice, required this.onTap, super.key});

  final Invoice invoice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chip = _statusVisual(invoice.invoiceStatus);

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          height: 62,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: AppColors.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.receipt_long,
                    size: 16,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invoice.numberLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelLarge.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      Text(
                        'Mã CQT: ${invoice.taxCodeLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelSmall.copyWith(
                          fontSize: 10,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${MoneyFormat.group(invoice.totalVnd)}đ',
                      style: AppTypography.labelLarge.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      key: ValueKey('status-chip-${invoice.id}'),
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: chip.background,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Text(
                        chip.label,
                        style: AppTypography.labelSmall.copyWith(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: chip.foreground,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                const Text(
                  '›',
                  style: TextStyle(
                    fontSize: 18,
                    color: AppColors.muted,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static ({String label, Color background, Color foreground}) _statusVisual(
    String status,
  ) => switch (status) {
    InvoiceStatuses.issued => (
      label: 'Đã phát hành',
      // UI M-40: successLight; test f21 cũng khóa successLight.
      background: AppColors.successLight,
      foreground: AppColors.success,
    ),
    InvoiceStatuses.error => (
      label: 'Lỗi — gửi lại',
      background: AppColors.errorLight,
      foreground: AppColors.error,
    ),
    _ => (
      label: 'Chờ phát hành',
      background: AppColors.warningLight,
      foreground: AppColors.warning,
    ),
  };
}
