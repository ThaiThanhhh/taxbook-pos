import 'dart:async';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/domain/report_exporter.dart';
import 'package:dt13_pos/features/reports/domain/report_models.dart'
    as export_models;
import 'package:dt13_pos/features/reports/presentation/widgets/report_export_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class DailyProfitScreen extends ConsumerStatefulWidget {
  const DailyProfitScreen({super.key, this.initialDate});

  final DateTime? initialDate;

  @override
  ConsumerState<DailyProfitScreen> createState() => _DailyProfitScreenState();
}

class _DailyProfitScreenState extends ConsumerState<DailyProfitScreen> {
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? reportClockNow();
    _selectedDate = DateTime(base.year, base.month, base.day);
  }

  void _shiftDate(int days) {
    setState(() {
      _selectedDate = _selectedDate.add(Duration(days: days));
    });
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked == null || !mounted) return;
    final day = DateTime(picked.year, picked.month, picked.day);
    if (day != _selectedDate) {
      setState(() => _selectedDate = day);
    }
  }

  void _showExport(
    BuildContext context, {
    required int revenueVnd,
    required int expenseVnd,
    required int profitVnd,
  }) {
    final exportData = export_models.DailyProfit(
      date: _selectedDate,
      revenueVnd: revenueVnd,
      expenseVnd: expenseVnd,
      profitVnd: profitVnd,
    );
    unawaited(
      ReportExportSheet.show(
        context,
        title: 'Xuất báo cáo lãi/lỗ',
        textContent: ReportExporter.formatDailyProfitText(exportData),
        csvContent: ReportExporter.formatDailyProfitCsv(exportData),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profitAsync = ref.watch(dailyProfitProvider(_selectedDate));
    final profit = profitAsync.value;

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        titleSpacing: 4,
        titleTextStyle: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.onPrimary,
        ),
        title: const Text('Báo cáo ngày'),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_today),
            tooltip: 'Chọn ngày',
            onPressed: () => unawaited(_selectDate()),
          ),
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Xuất báo cáo',
            onPressed:
                profit != null &&
                    (profit.revenueVnd != 0 || profit.expenseVnd != 0)
                ? () => _showExport(
                    context,
                    revenueVnd: profit.revenueVnd,
                    expenseVnd: profit.expenseVnd,
                    profitVnd: profit.profitVnd,
                  )
                : null,
          ),
        ],
      ),
      bottomNavigationBar: const AppBottomNavBar(selectedIndex: 1),
      body: SafeArea(
        bottom: true,
        child: Column(
          children: [
            Padding(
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
                      onPressed: () => _shiftDate(-1),
                    ),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => unawaited(_selectDate()),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Ngày: ${DateFormat('dd/MM/yyyy').format(_selectedDate)}',
                            textAlign: TextAlign.center,
                            style: AppTypography.titleSmall,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      tooltip: 'Ngày sau',
                      onPressed: () => _shiftDate(1),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: profitAsync.when(
                data: (profit) {
                  if (profit.revenueVnd == 0 && profit.expenseVnd == 0) {
                    return const EmptyState(
                      title: 'Chưa có giao dịch',
                      message: 'Doanh thu và chi phí trong ngày sẽ hiện ở đây.',
                    );
                  }

                  final totalFlow =
                      profit.revenueVnd.abs() + profit.expenseVnd.abs();
                  final revenueRatio = totalFlow > 0
                      ? (profit.revenueVnd.abs() / totalFlow).clamp(0.0, 1.0)
                      : 0.5;
                  final marginPercent = profit.revenueVnd > 0
                      ? (profit.profitVnd * 100 / profit.revenueVnd)
                      : null;

                  return ListView(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.padding,
                      AppSpacing.padding,
                      AppSpacing.padding,
                      MediaQuery.paddingOf(context).bottom + 24,
                    ),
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
                        label: profit.isLoss
                            ? 'Lỗ trong ngày'
                            : 'Lãi trong ngày',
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
                        onPressed: () => _showExport(
                          context,
                          revenueVnd: profit.revenueVnd,
                          expenseVnd: profit.expenseVnd,
                          profitVnd: profit.profitVnd,
                        ),
                        icon: const Icon(Icons.ios_share),
                        label: const Text('Xuất báo cáo (Text / CSV)'),
                      ),
                    ],
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => ErrorState(
                  message: 'Không tải được báo cáo. Vui lòng thử lại.',
                  onRetry: () =>
                      ref.invalidate(dailyProfitProvider(_selectedDate)),
                ),
              ),
            ),
          ],
        ),
      ),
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
