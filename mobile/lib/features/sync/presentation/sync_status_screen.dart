import 'dart:async';

import 'package:dt13_pos/core/ports/outbox_queue_entry.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/sync/presentation/outbox_queue_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-91 · Trạng thái đồng bộ / hàng đợi chờ gửi (F18).
///
/// Mở full-page qua [AppRoutes.syncStatus] (ví dụ từ Cài đặt), hoặc dạng
/// bottom sheet qua [showSyncStatusSheet] đè lên màn lịch sử đang mở.
class SyncStatusScreen extends ConsumerWidget {
  const SyncStatusScreen({super.key});

  /// Nhãn CTA full-width — test f18_cta_text_includes_count đọc chuỗi này.
  static String retryAllCtaLabel(int count) => 'Gửi lại tất cả ($count đơn)';

  static const String emptyTitle = 'Không có đơn chờ gửi';
  static const String emptyMessage = 'Mọi đơn đã được gửi lên máy chủ.';
  static const String errorMessage = 'Không đọc được hàng đợi trên máy.';
  static const String footnote = 'Đơn được gửi theo đúng thứ tự đã tạo';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(outboxQueueProvider);

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        foregroundColor: AppColors.ink,
        title: const Text('Trạng thái đồng bộ'),
        leading: IconButton(
          tooltip: 'Quay lại',
          icon: const Icon(Icons.arrow_back, color: AppColors.ink),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.history);
            }
          },
        ),
      ),
      body: _SyncQueuePanel(
        queue: queue,
        onRetryAll: () => ref.read(syncRequestHubProvider).requestSync(),
        onReload: () => ref.invalidate(outboxQueueProvider),
        onOpenDetail: (orderId) =>
            context.push(AppRoutes.historyDetailLocation(orderId)),
      ),
    );
  }
}

/// Sheet "Chờ gửi" đè lên màn đang mở. Không nhúng AppBar của màn dưới.
Future<void> showSyncStatusSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: AppColors.ink.withValues(alpha: 0.35),
    builder: (sheetContext) {
      return _SyncStatusSheetHost(
        onOpenDetail: (orderId) {
          Navigator.of(sheetContext).pop();
          unawaited(context.push(AppRoutes.historyDetailLocation(orderId)));
        },
      );
    },
  );
}

class _SyncStatusSheetHost extends ConsumerWidget {
  const _SyncStatusSheetHost({required this.onOpenDetail});

  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(outboxQueueProvider);
    final count = queue.asData?.value.length ?? 0;
    // Rỗng: sheet vừa nội dung. Có đơn: cao hơn để list cuộn, nút vẫn neo đáy.
    final fraction = count == 0 ? 0.46 : 0.72;
    final height = MediaQuery.sizeOf(context).height * fraction;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        color: AppColors.surface,
        elevation: 8,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: double.infinity,
          height: height,
          child: SafeArea(
            top: false,
            child: _SyncQueuePanel(
              queue: queue,
              onRetryAll: () => ref.read(syncRequestHubProvider).requestSync(),
              onReload: () => ref.invalidate(outboxQueueProvider),
              onOpenDetail: onOpenDetail,
            ),
          ),
        ),
      ),
    );
  }
}

/// Nội dung sheet/màn: tay kéo, tiêu đề, list hoặc rỗng, CTA neo đáy, chú thích.
class _SyncQueuePanel extends StatelessWidget {
  const _SyncQueuePanel({
    required this.queue,
    required this.onRetryAll,
    required this.onReload,
    required this.onOpenDetail,
  });

  final AsyncValue<List<OutboxQueueEntry>> queue;
  final VoidCallback onRetryAll;
  final VoidCallback onReload;
  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final count = queue.asData?.value.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.padding,
            16,
            AppSpacing.padding,
            8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Chờ gửi  ($count)',
                  style: AppTypography.titleSmall.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
              if (count > 0)
                TextButton(
                  onPressed: onRetryAll,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.actionOrange,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, AppSpacing.minTapTarget),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'Gửi lại tất cả',
                    style: AppTypography.labelLarge.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.actionOrange,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Flexible(
          child: _QueueBody(
            queue: queue,
            onReload: onReload,
            onOpenDetail: onOpenDetail,
          ),
        ),
        const Divider(height: 1, color: AppColors.line),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.padding,
            12,
            AppSpacing.padding,
            8,
          ),
          child: SizedBox(
            height: 50,
            width: double.infinity,
            child: FilledButton(
              onPressed: count > 0 ? onRetryAll : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.actionOrange,
                foregroundColor: AppColors.onActionOrange,
                disabledBackgroundColor: AppColors.disabledBackground,
                disabledForegroundColor: AppColors.onDisabled,
                elevation: 0,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(14)),
                ),
                textStyle: AppTypography.button.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(SyncStatusScreen.retryAllCtaLabel(count)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            SyncStatusScreen.footnote,
            textAlign: TextAlign.center,
            style: AppTypography.labelSmall.copyWith(
              fontSize: 10,
              color: AppColors.faint,
            ),
          ),
        ),
      ],
    );
  }
}

class _QueueBody extends StatelessWidget {
  const _QueueBody({
    required this.queue,
    required this.onReload,
    required this.onOpenDetail,
  });

  final AsyncValue<List<OutboxQueueEntry>> queue;
  final VoidCallback onReload;
  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context) {
    return queue.when(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      loading: () => const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Đang tải hàng đợi'),
      ),
      error: (_, _) => Center(
        child: SingleChildScrollView(
          child: ErrorState(
            message: SyncStatusScreen.errorMessage,
            onRetry: onReload,
          ),
        ),
      ),
      data: (entries) => entries.isEmpty
          ? const Center(
              child: EmptyState(
                title: SyncStatusScreen.emptyTitle,
                message: SyncStatusScreen.emptyMessage,
                icon: Icons.cloud_done_outlined,
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.padding,
                vertical: 4,
              ),
              itemCount: entries.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final entry = entries[index];
                return _OutboxQueueRow(
                  key: ValueKey(entry.orderId),
                  index: index + 1,
                  entry: entry,
                  onTap: () => onOpenDetail(entry.orderId),
                );
              },
            ),
    );
  }
}

class _OutboxQueueRow extends StatelessWidget {
  const _OutboxQueueRow({
    required this.index,
    required this.entry,
    required this.onTap,
    super.key,
  });

  final int index;
  final OutboxQueueEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chipLabel = entry.isError ? 'Lỗi — thử lại' : 'Chờ gửi';
    final chipFg = entry.isError ? AppColors.error : AppColors.warning;
    final chipBg = entry.isError
        ? AppColors.errorLight
        : AppColors.warningContainer;

    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 50,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$index',
                    style: AppTypography.labelSmall.copyWith(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.tempNumber,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelLarge.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      Text(
                        vnTimeLabel(entry.createdAtUtc),
                        style: AppTypography.labelSmall.copyWith(
                          fontSize: 9.5,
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
                      '${MoneyFormat.group(entry.totalVnd)}đ',
                      style: AppTypography.labelLarge.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: chipBg,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        chipLabel,
                        style: AppTypography.labelSmall.copyWith(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: chipFg,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.primary),
                  ),
                  child: const Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: AppColors.primary,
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
