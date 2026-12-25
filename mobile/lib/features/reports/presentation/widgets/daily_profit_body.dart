import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Nội dung Báo cáo ngày dùng chung giữa [DailyProfitScreen] và [ReportsHubScreen].
class DailyProfitBody extends StatelessWidget {
  const DailyProfitBody({
    required this.selectedDate,
    required this.profitAsync,
    required this.onShiftDate,
    required this.onSelectDate,
    required this.onRetry,
    required this.onExport,
    this.header,
    super.key,
  });

  final DateTime selectedDate;
  final AsyncValue<DailyProfit> profitAsync;
  final ValueChanged<int> onShiftDate;
  final VoidCallback onSelectDate;
  final VoidCallback onRetry;
  final ValueChanged<DailyProfit> onExport;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 24;

    return CustomScrollView(
      slivers: [
        if (header != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.padding,
                AppSpacing.padding,
                AppSpacing.padding,
                0,
              ),
              child: header,
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.padding,
              12,
              AppSpacing.padding,
              4,
            ),
            child: AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Ngày trước',
                    onPressed: () => onShiftDate(-1),
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: onSelectDate,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Ngày: ${DateFormat('dd/MM/yyyy').format(selectedDate)}',
                          textAlign: TextAlign.center,
                          style: AppTypography.titleSmall,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Ngày sau',
                    onPressed: () => onShiftDate(1),
                  ),
                ],
              ),
            ),
          ),
        ),
        ...profitAsync.when(
          data: (profit) {
            if (profit.revenueVnd == 0 && profit.expenseVnd == 0) {
              return [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    title: 'Chưa có giao dịch',
                    message: 'Doanh thu và chi phí trong ngày sẽ hiện ở đây.',
                  ),
                ),
              ];
            }

            final totalFlow = profit.revenueVnd.abs() + profit.expenseVnd.abs();
            final revenueRatio = totalFlow > 0
                ? (profit.revenueVnd.abs() / totalFlow).clamp(0.0, 1.0)
                : 0.5;
            final marginPercent = profit.revenueVnd > 0
                ? (profit.profitVnd * 100 / profit.revenueVnd)
                : null;

            return [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.padding,
                  AppSpacing.padding,
                  AppSpacing.padding,
                  bottomPadding,
                ),
                sliver: SliverList.list(
                  children: [
                    _RevenueExpenseRatioCard(
                      revenueRatio: revenueRatio,
                      isLoss: profit.isLoss,
                      marginPercent: marginPercent,
                    ),
                    const SizedBox(height: 12),
                    _AmountRow(
                      label: 'Tổng doanh thu',
                      amount: profit.revenueVnd,
                      icon: Icons.trending_up,
                      accentColor: AppColors.success,
                    ),
                    const SizedBox(height: 12),
                    _AmountRow(
                      label: 'Tổng chi phí',
                      amount: profit.expenseVnd,
                      icon: Icons.receipt_long_outlined,
                      accentColor: AppColors.error,
                    ),
                    const SizedBox(height: 12),
                    _AmountRow(
                      label: profit.isLoss ? 'Lỗ trong ngày' : 'Lãi trong ngày',
                      amount: profit.profitVnd,
                      icon: profit.isLoss
                          ? Icons.warning_amber_rounded
                          : Icons.savings_outlined,
                      accentColor: profit.isLoss
                          ? AppColors.error
                          : AppColors.primary,
                      emphasized: true,
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton.icon(
                      onPressed: () => onExport(profit),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Xuất báo cáo (Text / CSV)'),
                    ),
                  ],
                ),
              ),
            ];
          },
          loading: () => const [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            ),
          ],
          error: (_, _) => [
            SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorState(
                message: 'Không tải được báo cáo. Vui lòng thử lại.',
                onRetry: onRetry,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RevenueExpenseRatioCard extends StatelessWidget {
  const _RevenueExpenseRatioCard({
    required this.revenueRatio,
    required this.isLoss,
    this.marginPercent,
  });

  final double revenueRatio;
  final bool isLoss;
  final double? marginPercent;

  @override
  Widget build(BuildContext context) {
    final revPct = (revenueRatio * 100).round();
    final expPct = 100 - revPct;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Cơ cấu Thu – Chi',
                  style: AppTypography.titleSmall,
                ),
              ),
              if (marginPercent != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: (isLoss ? AppColors.error : AppColors.success)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Biên LN: ${marginPercent!.toStringAsFixed(1)}%',
                    style: AppTypography.bodySmall.copyWith(
                      color: isLoss ? AppColors.error : AppColors.success,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  if (revPct > 0)
                    Expanded(
                      flex: revPct,
                      child: Container(color: AppColors.success),
                    ),
                  if (expPct > 0)
                    Expanded(
                      flex: expPct,
                      child: Container(color: AppColors.error),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Thu: $revPct%',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.success,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Chi: $expPct%',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.amount,
    required this.icon,
    required this.accentColor,
    this.emphasized = false,
  });

  final String label;
  final int amount;
  final IconData icon;
  final Color accentColor;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accentColor, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: emphasized
                  ? AppTypography.titleSmall
                  : AppTypography.bodyLarge,
            ),
          ),
          MoneyText(amount),
        ],
      ),
    );
  }
}
