import 'dart:async';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/domain/report_exporter.dart';
import 'package:dt13_pos/features/reports/domain/report_models.dart'
    as export_models;
import 'package:dt13_pos/features/reports/presentation/widgets/daily_profit_body.dart';
import 'package:dt13_pos/features/reports/presentation/widgets/report_export_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
            disabledColor: Colors.white.withValues(alpha: 0.45),
            onPressed:
                profit != null &&
                    (profit.revenueVnd != 0 || profit.expenseVnd != 0)
                ? () => _showExport(context, profit)
                : null,
          ),
        ],
      ),
      bottomNavigationBar: const AppBottomNavBar(selectedIndex: 1),
      body: SafeArea(
        bottom: true,
        child: DailyProfitBody(
          selectedDate: _selectedDate,
          profitAsync: profitAsync,
          onShiftDate: _shiftDate,
          onSelectDate: () => unawaited(_selectDate()),
          onRetry: () => ref.invalidate(dailyProfitProvider(_selectedDate)),
          onExport: (data) => _showExport(context, data),
        ),
      ),
    );
  }
}
