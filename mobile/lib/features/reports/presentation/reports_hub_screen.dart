import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/domain/report_exporter.dart';
import 'package:dt13_pos/features/reports/domain/report_models.dart'
    as export_models;
import 'package:dt13_pos/features/reports/presentation/widgets/daily_profit_body.dart';
import 'package:dt13_pos/features/reports/presentation/widgets/report_export_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Tab Báo cáo kinh doanh: mở lối nhanh sang Báo cáo dòng tiền (M-61)
/// và hiển thị trực tiếp Báo cáo ngày ngay bên dưới.
class ReportsHubScreen extends ConsumerStatefulWidget {
  const ReportsHubScreen({
    super.key,
    this.showBottomNav = true,
    this.initialDate,
  });

  final bool showBottomNav;
  final DateTime? initialDate;

  @override
  ConsumerState<ReportsHubScreen> createState() => _ReportsHubScreenState();
}

class _ReportsHubScreenState extends ConsumerState<ReportsHubScreen> {
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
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

  void _showExport(BuildContext context, DailyProfit profit) {
    final exportData = export_models.DailyProfit(
      date: _selectedDate,
      revenueVnd: profit.revenueVnd,
      expenseVnd: profit.expenseVnd,
      profitVnd: profit.profitVnd,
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
        automaticallyImplyLeading: false,
        title: const Text('Báo cáo kinh doanh'),
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_today),
            tooltip: 'Chọn ngày',
            onPressed: () => unawaited(_selectDate()),
          ),
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Xuất báo cáo',
            disabledColor: Colors.white.withValues(alpha: 0.45),
            onPressed:
                profit != null &&
                    (profit.revenueVnd != 0 || profit.expenseVnd != 0)
                ? () => _showExport(context, profit)
                : null,
          ),
        ],
      ),
      bottomNavigationBar: widget.showBottomNav
          ? const AppBottomNavBar(selectedIndex: 1)
          : null,
      body: SafeArea(
        bottom: true,
        child: DailyProfitBody(
          selectedDate: _selectedDate,
          profitAsync: profitAsync,
          onShiftDate: _shiftDate,
          onSelectDate: () => unawaited(_selectDate()),
          onRetry: () => ref.invalidate(dailyProfitProvider(_selectedDate)),
          onExport: (data) => _showExport(context, data),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CashflowShortcutCard(
                onTap: () => unawaited(context.push(AppRoutes.cashflow)),
              ),
              const SizedBox(height: 16),
              const Text('Báo cáo ngày', style: AppTypography.titleSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _CashflowShortcutCard extends StatelessWidget {
  const _CashflowShortcutCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.swap_vert_rounded,
                  color: AppColors.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Báo cáo dòng tiền',
                      style: AppTypography.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Theo dõi tiền vào, tiền ra và dòng tiền ròng theo ngày.',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
