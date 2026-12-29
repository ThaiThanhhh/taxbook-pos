import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class ReportsHubScreen extends ConsumerWidget {
  const ReportsHubScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = reportClockNow();
    final today = DateTime(now.year, now.month, now.day);
    final todayProfitAsync = ref.watch(dailyProfitProvider(today));

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Báo cáo kinh doanh'),
      ),
      bottomNavigationBar: showBottomNav
          ? const AppBottomNavBar(selectedIndex: 1)
          : null,
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.padding),
        children: [
          AppCard(
            child: InkWell(
              borderRadius: BorderRadius.circular(AppSpacing.radius),
              onTap: () => context.push(AppRoutes.dailyProfit),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.insights_outlined,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Tổng quan hôm nay (${DateFormat('dd/MM/yyyy').format(today)})',
                          style: AppTypography.titleSmall,
                        ),
                      ),
                      Text(
                        'Chi tiết',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: AppColors.primary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  todayProfitAsync.when(
                    data: (profit) => Row(
                      children: [
                        Expanded(
                          child: _QuickKpiColumn(
                            label: 'Doanh thu',
                            amount: profit.revenueVnd,
                            color: AppColors.success,
                          ),
                        ),
                        Expanded(
                          child: _QuickKpiColumn(
                            label: 'Chi phí',
                            amount: profit.expenseVnd,
                            color: AppColors.error,
                          ),
                        ),
                        Expanded(
                          child: _QuickKpiColumn(
                            label: profit.isLoss ? 'Lỗ hôm nay' : 'Lãi hôm nay',
                            amount: profit.profitVnd,
                            color: profit.isLoss
                                ? AppColors.error
                                : AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    loading: () => const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: LinearProgressIndicator(),
                    ),
                    error: (_, _) => Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Chưa tải được số liệu hôm nay.',
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(dailyProfitProvider(today)),
                          child: const Text('Thử lại'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Báo cáo & Kê khai', style: AppTypography.titleSmall),
          const SizedBox(height: 12),
          _ReportTileCard(
            icon: Icons.edit_note_outlined,
            title: 'Nhập chi phí tay',
            subtitle:
                'Ghi nhận trực tiếp khoản chi phí không qua quét hóa đơn vào sổ chi phí.',
            onTap: () => context.push(AppRoutes.manualExpense),
          ),
        ],
      ),
    );
  }
}

class _QuickKpiColumn extends StatelessWidget {
  const _QuickKpiColumn({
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
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        DefaultTextStyle.merge(
          style: AppTypography.bodyMedium.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
          child: MoneyText(amount),
        ),
      ],
    );
  }
}

class _ReportTileCard extends StatelessWidget {
  const _ReportTileCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                child: Icon(icon, color: AppColors.primary),
              ),
              const SizedBox(width: AppSpacing.padding),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
