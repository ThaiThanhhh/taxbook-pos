import 'dart:async';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/data/reports_repository.dart';
import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/domain/report_exporter.dart';
import 'package:dt13_pos/features/reports/presentation/widgets/report_export_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

enum _CashflowRangePreset {
  today('Hôm nay'),
  last7Days('7 ngày qua'),
  thisMonth('Tháng này'),
  custom('Tùy chọn');

  const _CashflowRangePreset(this.label);
  final String label;
}

/// M-61 · Báo cáo dòng tiền theo ngày (`GET /reports/cashflow`).
class CashflowScreen extends ConsumerStatefulWidget {
  const CashflowScreen({super.key, this.initialRange});

  final DateTimeRange? initialRange;

  @override
  ConsumerState<CashflowScreen> createState() => _CashflowScreenState();
}

class _CashflowScreenState extends ConsumerState<CashflowScreen> {
  late DateTimeRange _range;
  _CashflowRangePreset _preset = _CashflowRangePreset.last7Days;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialRange;
    if (initial != null) {
      _range = _dateOnly(initial);
      _preset = _CashflowRangePreset.custom;
    } else {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      _range = DateTimeRange(
        start: today.subtract(const Duration(days: 6)),
        end: today,
      );
      _preset = _CashflowRangePreset.last7Days;
    }
  }

  static DateTimeRange _dateOnly(DateTimeRange r) => DateTimeRange(
    start: DateTime(r.start.year, r.start.month, r.start.day),
    end: DateTime(r.end.year, r.end.month, r.end.day),
  );

  void _applyPreset(_CashflowRangePreset preset) {
    if (preset == _CashflowRangePreset.custom) {
      unawaited(_pickRange());
      return;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final DateTimeRange nextRange;
    switch (preset) {
      case _CashflowRangePreset.today:
        nextRange = DateTimeRange(start: today, end: today);
      case _CashflowRangePreset.last7Days:
        nextRange = DateTimeRange(
          start: today.subtract(const Duration(days: 6)),
          end: today,
        );
      case _CashflowRangePreset.thisMonth:
        nextRange = DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: today,
        );
      case _CashflowRangePreset.custom:
        return;
    }
    setState(() {
      _preset = preset;
      _range = nextRange;
    });
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      initialDateRange: _range,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _preset = _CashflowRangePreset.custom;
      _range = _dateOnly(picked);
    });
  }

  void _showExport(BuildContext context, List<CashflowDay> days) {
    final stamp = DateFormat('yyyyMMdd').format(_range.end);
    unawaited(
      ReportExportSheet.show(
        context,
        title: 'Xuất báo cáo dòng tiền',
        textContent: ReportExporter.formatCashflowText(
          days,
          from: _range.start,
          to: _range.end,
        ),
        csvContent: ReportExporter.formatCashflowCsv(days),
        csvFileName: 'bao_cao_dong_tien_$stamp.csv',
      ),
    );
  }

  static List<CashflowDay> _prepareDisplayDays(List<CashflowDay> days) {
    final sorted = List<CashflowDay>.from(days)
      ..sort((a, b) => b.date.compareTo(a.date));
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('dd/MM/yyyy');
    final cashflowAsync = ref.watch(
      cashflowProvider(from: _range.start, to: _range.end),
    );
    final rawDays = cashflowAsync.value;
    final displayDays = rawDays == null
        ? const <CashflowDay>[]
        : _prepareDisplayDays(rawDays);
    final hasExportData = displayDays.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        titleSpacing: 4,
        titleTextStyle: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.onPrimary,
        ),
        title: const Text('Báo cáo dòng tiền'),
        actions: [
          IconButton(
            icon: const Icon(Icons.date_range),
            tooltip: 'Chọn khoảng ngày',
            onPressed: () => unawaited(_pickRange()),
          ),
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Xuất báo cáo',
            disabledColor: Colors.white.withValues(alpha: 0.45),
            onPressed: hasExportData
                ? () => _showExport(context, displayDays)
                : null,
          ),
        ],
      ),
      bottomNavigationBar: const AppBottomNavBar(selectedIndex: 1),
      body: SafeArea(
        bottom: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.padding,
                12,
                AppSpacing.padding,
                8,
              ),
              child: Text(
                'Từ ${dateFormat.format(_range.start)} '
                'đến ${dateFormat.format(_range.end)}',
                style: AppTypography.titleSmall,
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.padding,
                ),
                itemCount: _CashflowRangePreset.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final preset = _CashflowRangePreset.values[index];
                  return ChoiceChip(
                    label: Text(preset.label),
                    selected: _preset == preset,
                    onSelected: (_) => _applyPreset(preset),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: cashflowAsync.when(
                data: (days) {
                  final sortedDays = _prepareDisplayDays(days);
                  if (sortedDays.isEmpty) {
                    return const EmptyState(
                      title: 'Chưa có giao dịch dòng tiền',
                      message:
                          'Tiền vào và tiền ra theo ngày trong khoảng này sẽ hiện ở đây.',
                    );
                  }

                  final totalInflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.inflowVnd,
                  );
                  final totalOutflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.outflowVnd,
                  );
                  final totalCashInflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.cashInflowVnd,
                  );
                  final totalCashOutflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.cashOutflowVnd,
                  );
                  final totalBankInflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.bankInflowVnd,
                  );
                  final totalBankOutflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.bankOutflowVnd,
                  );
                  final totalOtherInflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.otherInflowVnd,
                  );
                  final totalOtherOutflow = sortedDays.fold<int>(
                    0,
                    (sum, d) => sum + d.otherOutflowVnd,
                  );
                  final totalNet = totalInflow - totalOutflow;
                  final showDailyBreakdown = sortedDays.length > 1;
                  final singleDayLabel = sortedDays.length == 1
                      ? (sortedDays.first.parsedDate != null
                            ? dateFormat.format(sortedDays.first.parsedDate!)
                            : sortedDays.first.date)
                      : null;

                  return ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.padding,
                      4,
                      AppSpacing.padding,
                      MediaQuery.paddingOf(context).bottom + 24,
                    ),
                    itemCount: showDailyBreakdown ? sortedDays.length + 2 : 1,
                    separatorBuilder: (_, index) =>
                        SizedBox(height: index == 1 ? 8 : 12),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _CashflowSummaryCard(
                          subtitle: singleDayLabel == null
                              ? null
                              : 'Ngày $singleDayLabel',
                          totalInflow: totalInflow,
                          totalOutflow: totalOutflow,
                          totalNet: totalNet,
                          cashInflow: totalCashInflow,
                          cashOutflow: totalCashOutflow,
                          bankInflow: totalBankInflow,
                          bankOutflow: totalBankOutflow,
                          otherInflow: totalOtherInflow,
                          otherOutflow: totalOtherOutflow,
                        );
                      }
                      if (index == 1) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Chi tiết theo ngày (${sortedDays.length} ngày)',
                            style: AppTypography.titleSmall,
                          ),
                        );
                      }
                      return _CashflowDayCard(
                        day: sortedDays[index - 2],
                        dateFormat: dateFormat,
                      );
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => ErrorState(
                  message: error is CashflowEndpointUnavailableException
                      ? error.toString()
                      : 'Không tải được báo cáo dòng tiền. Vui lòng thử lại.',
                  onRetry: () => ref.invalidate(
                    cashflowProvider(from: _range.start, to: _range.end),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashflowSummaryCard extends StatelessWidget {
  const _CashflowSummaryCard({
    required this.totalInflow,
    required this.totalOutflow,
    required this.totalNet,
    this.subtitle,
    this.cashInflow = 0,
    this.cashOutflow = 0,
    this.bankInflow = 0,
    this.bankOutflow = 0,
    this.otherInflow = 0,
    this.otherOutflow = 0,
  });

  final String? subtitle;
  final int totalInflow;
  final int totalOutflow;
  final int totalNet;
  final int cashInflow;
  final int cashOutflow;
  final int bankInflow;
  final int bankOutflow;
  final int otherInflow;
  final int otherOutflow;

  bool get _hasBreakdown =>
      cashInflow > 0 ||
      cashOutflow > 0 ||
      bankInflow > 0 ||
      bankOutflow > 0 ||
      otherInflow > 0 ||
      otherOutflow > 0;

  @override
  Widget build(BuildContext context) {
    final totalFlow = totalInflow.abs() + totalOutflow.abs();
    final inflowPct = totalFlow > 0
        ? ((totalInflow.abs() / totalFlow) * 100).round().clamp(0, 100)
        : 0;
    final outflowPct = totalFlow > 0 ? 100 - inflowPct : 0;
    final isNegative = totalNet < 0;
    final isBalanced = totalNet == 0;
    final statusLabel = isNegative
        ? 'Dòng tiền âm'
        : isBalanced
        ? 'Dòng tiền cân bằng'
        : 'Dòng tiền dương';
    final statusColor = isNegative
        ? AppColors.error
        : isBalanced
        ? AppColors.textSecondary
        : AppColors.success;
    final netColor = isNegative
        ? AppColors.error
        : isBalanced
        ? AppColors.textPrimary
        : AppColors.primary;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Tổng quan dòng tiền',
                      style: AppTypography.titleSmall,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  statusLabel,
                  style: AppTypography.bodySmall.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: netColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Dòng tiền ròng',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    MoneyFormat.format(totalNet),
                    maxLines: 1,
                    softWrap: false,
                    style: AppTypography.titleMedium.copyWith(
                      color: netColor,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _SummaryMetric(
                    label: 'Tiền vào',
                    amount: totalInflow,
                    color: AppColors.success,
                  ),
                ),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  color: AppColors.border,
                ),
                Expanded(
                  child: _SummaryMetric(
                    label: 'Tiền ra',
                    amount: totalOutflow,
                    color: AppColors.error,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 10,
              child: totalFlow == 0
                  ? Container(color: AppColors.background)
                  : Row(
                      children: [
                        if (inflowPct > 0)
                          Expanded(
                            flex: inflowPct,
                            child: Container(color: AppColors.success),
                          ),
                        if (outflowPct > 0)
                          Expanded(
                            flex: outflowPct,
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
                'Vào: $inflowPct%',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.success,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Ra: $outflowPct%',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (_hasBreakdown) ...[
            const Divider(height: 22),
            Text(
              'Phân bổ theo kênh thanh toán',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            _ChannelSummaryRow(
              icon: Icons.payments_outlined,
              label: 'Tiền mặt',
              inflow: cashInflow,
              outflow: cashOutflow,
            ),
            const SizedBox(height: 6),
            _ChannelSummaryRow(
              icon: Icons.account_balance_outlined,
              label: 'Chuyển khoản',
              inflow: bankInflow,
              outflow: bankOutflow,
            ),
            if (otherInflow > 0 || otherOutflow > 0) ...[
              const SizedBox(height: 6),
              _ChannelSummaryRow(
                icon: Icons.credit_card_outlined,
                label: 'Khác / Thẻ',
                inflow: otherInflow,
                outflow: otherOutflow,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ChannelSummaryRow extends StatelessWidget {
  const _ChannelSummaryRow({
    required this.icon,
    required this.label,
    required this.inflow,
    required this.outflow,
  });

  final IconData icon;
  final String label;
  final int inflow;
  final int outflow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      inflow == 0
                          ? 'Vào: 0 ${MoneyFormat.symbol}'
                          : 'Vào: +${MoneyFormat.format(inflow)}',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.success,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 2,
                  ),
                  color: AppColors.border,
                ),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      outflow == 0
                          ? 'Ra: 0 ${MoneyFormat.symbol}'
                          : 'Ra: -${MoneyFormat.format(outflow)}',
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.error,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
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

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            MoneyFormat.format(amount),
            maxLines: 1,
            softWrap: false,
            style: AppTypography.bodyMedium.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _CashflowDayCard extends StatelessWidget {
  const _CashflowDayCard({required this.day, required this.dateFormat});

  final CashflowDay day;
  final DateFormat dateFormat;

  @override
  Widget build(BuildContext context) {
    final parsed = day.parsedDate;
    final dateLabel = parsed != null ? dateFormat.format(parsed) : day.date;
    final netColor = day.isNegative
        ? AppColors.error
        : day.netVnd == 0
        ? AppColors.textSecondary
        : AppColors.primary;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(dateLabel, style: AppTypography.titleSmall),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: netColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Ròng: ${MoneyFormat.format(day.netVnd)}',
                        maxLines: 1,
                        softWrap: false,
                        style: AppTypography.bodySmall.copyWith(
                          color: netColor,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _FlowDirectionTile(
                  icon: Icons.south_west_rounded,
                  label: 'Tiền vào',
                  amount: day.inflowVnd,
                  color: AppColors.success,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _FlowDirectionTile(
                  icon: Icons.north_east_rounded,
                  label: 'Tiền ra',
                  amount: day.outflowVnd,
                  color: AppColors.error,
                ),
              ),
            ],
          ),
          if (day.hasChannelBreakdown) ...[
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 8),
            _ChannelSummaryRow(
              icon: Icons.payments_outlined,
              label: 'Tiền mặt',
              inflow: day.cashInflowVnd,
              outflow: day.cashOutflowVnd,
            ),
            const SizedBox(height: 4),
            _ChannelSummaryRow(
              icon: Icons.account_balance_outlined,
              label: 'Chuyển khoản',
              inflow: day.bankInflowVnd,
              outflow: day.bankOutflowVnd,
            ),
            if (day.otherInflowVnd > 0 || day.otherOutflowVnd > 0) ...[
              const SizedBox(height: 4),
              _ChannelSummaryRow(
                icon: Icons.credit_card_outlined,
                label: 'Khác / Thẻ',
                inflow: day.otherInflowVnd,
                outflow: day.otherOutflowVnd,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _FlowDirectionTile extends StatelessWidget {
  const _FlowDirectionTile({
    required this.icon,
    required this.label,
    required this.amount,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AppTypography.labelSmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    MoneyFormat.format(amount),
                    maxLines: 1,
                    softWrap: false,
                    style: AppTypography.bodySmall.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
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
