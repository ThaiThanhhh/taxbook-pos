import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class ReportsHubScreen extends StatelessWidget {
  const ReportsHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Báo cáo kinh doanh')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.padding),
        children: [
          _ReportTileCard(
            icon: Icons.today_outlined,
            title: 'Báo cáo lãi / lỗ theo ngày',
            subtitle:
                'Xem tổng doanh thu, chi phí, lợi nhuận trong ngày và xuất Text / CSV.',
            onTap: () => context.push(AppRoutes.dailyProfit),
          ),
          const SizedBox(height: AppSpacing.padding),
          _ReportTileCard(
            icon: Icons.trending_up_outlined,
            title: 'Sản phẩm bán chạy',
            subtitle:
                'Thống kê số lượng bán và doanh thu từng mặt hàng theo khoảng ngày.',
            onTap: () => context.push(AppRoutes.topProducts),
          ),
        ],
      ),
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
