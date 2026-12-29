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

enum _RangePreset {
  today('Hôm nay'),
  last7Days('7 ngày qua'),
  thisMonth('Tháng này'),
  custom('Tùy chọn');

  const _RangePreset(this.label);
  final String label;
}

class TopProductsScreen extends ConsumerStatefulWidget {
  const TopProductsScreen({super.key, this.initialRange});

  final DateTimeRange? initialRange;

  @override
  ConsumerState<TopProductsScreen> createState() => _TopProductsScreenState();
}

class _TopProductsScreenState extends ConsumerState<TopProductsScreen> {
  late DateTimeRange _range;
  _RangePreset _preset = _RangePreset.thisMonth;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialRange;
    if (initial != null) {
      _range = _dateOnly(initial);
      _preset = _RangePreset.custom;
    } else {
      final now = reportClockNow();
      _range = DateTimeRange(
        start: DateTime(now.year, now.month, 1),
        end: DateTime(now.year, now.month, now.day),
      );
      _preset = _RangePreset.thisMonth;
    }
  }

  static DateTimeRange _dateOnly(DateTimeRange r) => DateTimeRange(
    start: DateTime(r.start.year, r.start.month, r.start.day),
    end: DateTime(r.end.year, r.end.month, r.end.day),
  );

  void _applyPreset(_RangePreset preset) {
    if (preset == _RangePreset.custom) {
      unawaited(_pickRange());
      return;
    }
    final now = reportClockNow();
    final today = DateTime(now.year, now.month, now.day);
    final DateTimeRange nextRange;
    switch (preset) {
      case _RangePreset.today:
        nextRange = DateTimeRange(start: today, end: today);
      case _RangePreset.last7Days:
        nextRange = DateTimeRange(
          start: today.subtract(const Duration(days: 6)),
          end: today,
        );
      case _RangePreset.thisMonth:
        nextRange = DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: today,
        );
      case _RangePreset.custom:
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
      _preset = _RangePreset.custom;
      _range = _dateOnly(picked);
    });
  }

  void _showExport(
    BuildContext context,
    List<export_models.TopProduct> products,
  ) {
    unawaited(
      ReportExportSheet.show(
        context,
        title: 'Xuất báo cáo sản phẩm bán chạy',
        textContent: ReportExporter.formatTopProductsText(
          products,
          from: _range.start,
          to: _range.end,
        ),
        csvContent: ReportExporter.formatTopProductsCsv(products),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('dd/MM/yyyy');
    final productsAsync = ref.watch(
      topProductsProvider(from: _range.start, to: _range.end),
    );
    final products = productsAsync.value;

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        titleSpacing: 4,
        titleTextStyle: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.onPrimary,
        ),
        title: const Text('Sản phẩm bán chạy'),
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
            onPressed: products != null && products.isNotEmpty
                ? () => _showExport(context, [
                    for (final item in products)
                      export_models.TopProduct(
                        productId: item.productId,
                        name: item.name,
                        qty: item.qty,
                        revenueVnd: item.revenueVnd,
                      ),
                  ])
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
                itemCount: _RangePreset.values.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final preset = _RangePreset.values[index];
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
              child: productsAsync.when(
                data: (products) {
                  if (products.isEmpty) {
                    return const EmptyState(
                      title: 'Chưa có dữ liệu',
                      message:
                          'Chưa có sản phẩm nào được bán trong khoảng này.',
                    );
                  }

                  final totalQty = products.fold<int>(
                    0,
                    (sum, item) => sum + item.qty,
                  );
                  final totalRevenue = products.fold<int>(
                    0,
                    (sum, item) => sum + item.revenueVnd,
                  );
                  final maxRevenue = products
                      .map((item) => item.revenueVnd)
                      .reduce((a, b) => a > b ? a : b);

                  return ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.padding,
                      4,
                      AppSpacing.padding,
                      MediaQuery.paddingOf(context).bottom + 24,
                    ),
                    itemCount: products.length + 1,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return AppCard(
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Tổng số lượng bán',
                                      style: AppTypography.bodySmall.copyWith(
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '$totalQty sản phẩm',
                                      style: AppTypography.titleSmall,
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    'Tổng doanh thu nhóm',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  MoneyText(totalRevenue),
                                ],
                              ),
                            ],
                          ),
                        );
                      }

                      final rank = index;
                      final item = products[index - 1];
                      final barRatio = maxRevenue > 0
                          ? (item.revenueVnd / maxRevenue).clamp(0.0, 1.0)
                          : 0.0;
                      final sharePercent = totalRevenue > 0
                          ? (item.revenueVnd * 100 / totalRevenue)
                          : 0.0;

                      return AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: rank == 1
                                      ? AppColors.warningContainer
                                      : Theme.of(
                                          context,
                                        ).colorScheme.primaryContainer,
                                  child: Text(
                                    '$rank',
                                    style: AppTypography.titleSmall.copyWith(
                                      color: rank == 1
                                          ? AppColors.warning
                                          : AppColors.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: AppTypography.titleSmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Đã bán: ${item.qty} • ${sharePercent.toStringAsFixed(0)}% doanh thu',
                                        style: AppTypography.bodySmall.copyWith(
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                MoneyText(item.revenueVnd),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: barRatio,
                                minHeight: 6,
                                backgroundColor: AppColors.background,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  rank == 1
                                      ? AppColors.warning
                                      : AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => ErrorState(
                  message: 'Không thể tải danh sách sản phẩm.',
                  onRetry: () => ref.invalidate(
                    topProductsProvider(from: _range.start, to: _range.end),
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
