import 'dart:async';

import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/core/widgets/outline_button.dart';
import 'package:dt13_pos/core/widgets/secondary_button.dart';
import 'package:dt13_pos/core/widgets/status_chip.dart';
import 'package:dt13_pos/features/sales/presentation/order_history_provider.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/order_history_filter_dialog.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/sync_banner.dart';
import 'package:dt13_pos/features/sync/presentation/sync_status_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SalesHistoryScreen extends ConsumerStatefulWidget {
  const SalesHistoryScreen({super.key});

  @override
  ConsumerState<SalesHistoryScreen> createState() => _SalesHistoryScreenState();
}

class _SalesHistoryScreenState extends ConsumerState<SalesHistoryScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _openFilters() async {
    FocusScope.of(context).unfocus();
    final options = await showDialog<OrderHistoryOptions>(
      context: context,
      builder: (_) => OrderHistoryFilterDialog(
        initial: ref.read(orderHistoryQueryProvider).filter.options,
        nowUtc: ref.read(clockProvider).nowUtc,
      ),
    );
    if (!mounted || options == null) return;
    ref.read(orderHistoryQueryProvider.notifier).setOptions(options);
  }

  void _clearFilters() {
    _code.clear();
    ref.read(orderHistoryQueryProvider.notifier).clearFilters();
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(orderHistoryQueryProvider);
    final page = ref.watch(orderHistoryPageProvider);
    final controller = ref.read(orderHistoryQueryProvider.notifier);
    final offset = query.offset;
    final hasPrevious = offset > 0;
    final hasNext = page.asData?.value.hasMore ?? false;
    final hasFilters = query.filter != noOrderHistoryFilter;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lịch sử bán hàng'),
        // Khi mở thẳng /history không có trang để pop, vẫn về được màn bán.
        leading: Navigator.canPop(context) || GoRouter.maybeOf(context) == null
            ? null
            : BackButton(onPressed: () => context.go(AppRoutes.home)),
        actions: [
          IconButton(
            tooltip: 'Trạng thái đồng bộ',
            icon: const Icon(Icons.sync),
            // Sheet đè lên chính màn này — AppBar và thẻ đơn thật ở phía sau.
            onPressed: () => unawaited(showSyncStatusSheet(context)),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SyncBanner(),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.padding),
              child: Row(
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _code,
                      hint: 'Tìm mã phiếu',
                      onChanged: controller.search,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.padding / 2),
                  OutlineButton(
                    label: query.filter.options == noOrderHistoryOptions
                        ? 'Bộ lọc'
                        : 'Đang lọc',
                    onPressed: _openFilters,
                  ),
                ],
              ),
            ),
            Expanded(
              child: page.when(
                skipLoadingOnRefresh: false,
                skipLoadingOnReload: false,
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    semanticsLabel: 'Đang tải đơn',
                  ),
                ),
                error: (_, _) => SingleChildScrollView(
                  child: ErrorState(
                    message: 'Không đọc được đơn đã lưu trên máy.',
                    onRetry: () => ref.invalidate(orderHistoryPageProvider),
                  ),
                ),
                data: (value) => value.entries.isEmpty
                    ? SingleChildScrollView(
                        child: EmptyState(
                          title: hasFilters
                              ? 'Không tìm thấy đơn'
                              : 'Chưa có đơn',
                          icon: Icons.receipt_long,
                          actionLabel: hasFilters ? 'Xóa lọc' : null,
                          onAction: hasFilters ? _clearFilters : null,
                        ),
                      )
                    : _HistoryList(
                        key: ValueKey(query),
                        entries: value.entries,
                      ),
              ),
            ),
            if (hasPrevious ||
                hasNext ||
                (hasFilters && page.asData?.value.entries.isNotEmpty == true))
              Padding(
                padding: const EdgeInsets.all(AppSpacing.padding / 2),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.padding / 2,
                  runSpacing: AppSpacing.padding / 2,
                  children: [
                    if (hasPrevious)
                      SecondaryButton(
                        label: 'Trang trước',
                        onPressed: () => controller.goToOffset(
                          offset - orderHistoryPageSize,
                        ),
                      ),
                    if (hasNext)
                      SecondaryButton(
                        label: 'Trang sau',
                        onPressed: () => controller.goToOffset(
                          offset + orderHistoryPageSize,
                        ),
                      ),
                    if (hasFilters &&
                        page.asData?.value.entries.isNotEmpty == true)
                      OutlineButton(label: 'Xóa lọc', onPressed: _clearFilters),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HistoryList extends StatelessWidget {
  const _HistoryList({required this.entries, super.key});

  final List<OrderHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final dayKeys = [
      for (final entry in entries) vnCalendarDayLabel(entry.createdAtUtc),
    ];
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.padding),
      itemCount: entries.length,
      separatorBuilder: (_, _) =>
          const SizedBox(height: AppSpacing.padding / 2),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final dayKey = dayKeys[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (index == 0 || dayKeys[index - 1] != dayKey)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.padding / 2),
                child: Semantics(
                  header: true,
                  child: Text(dayKey, style: AppTypography.titleSmall),
                ),
              ),
            _HistoryCard(key: ValueKey(entry.id), entry: entry),
          ],
        );
      },
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.entry, super.key});

  final OrderHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final entry = this.entry;
    final isCancelled = entry.isCancelled;
    final status = isCancelled
        ? SyncStatus.cancelled
        : switch (OrderHistoryStatus.fromOutbox(entry.outboxState)) {
            OrderHistoryStatus.synced => SyncStatus.synced,
            OrderHistoryStatus.waiting => SyncStatus.pending,
            OrderHistoryStatus.error => SyncStatus.failed,
          };
    return AppCard(
      onTap: () async {
        await context.push<void>(AppRoutes.historyDetailLocation(entry.id));
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.tempNumber, style: AppTypography.titleSmall),
          Text(vnTimeLabel(entry.createdAtUtc), style: AppTypography.bodyLarge),
          const SizedBox(height: AppSpacing.padding / 2),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.padding,
            runSpacing: AppSpacing.padding / 2,
            children: [
              StatusChip(status),
              Align(widthFactor: 1, child: MoneyText(entry.totalVnd)),
            ],
          ),
          if (isCancelled) ...[
            const SizedBox(height: 4),
            Text(
              entry.cancelReason != null
                  ? 'Lý do hủy: ${entry.cancelReason!.label}'
                  : 'Đơn đã hủy',
              style: AppTypography.bodySmall.copyWith(color: AppColors.error),
            ),
          ],
        ],
      ),
    );
  }
}
