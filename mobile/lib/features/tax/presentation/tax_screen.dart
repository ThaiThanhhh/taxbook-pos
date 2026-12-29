import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_profile.dart';
import 'package:dt13_pos/features/tax/data/tax_params_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:dt13_pos/features/tax/domain/tax_params.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/providers/tax_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _TaxPeriod {
  quarter1('Quý 1', 1, 3),
  quarter2('Quý 2', 4, 6),
  quarter3('Quý 3', 7, 9),
  quarter4('Quý 4', 10, 12),
  year('Cả năm 2026', 1, 12);

  const _TaxPeriod(this.label, this.startMonth, this.endMonth);

  final String label;
  final int startMonth;
  final int endMonth;

  DateTime get from => DateTime(2026, startMonth, 1);
  DateTime get to => DateTime(2026, endMonth + 1, 0);
}

class TaxScreen extends ConsumerStatefulWidget {
  const TaxScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  ConsumerState<TaxScreen> createState() => _TaxScreenState();
}

class _TaxScreenState extends ConsumerState<TaxScreen> {
  _TaxPeriod _selectedPeriod = _TaxPeriod.year;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(businessProfileNotifierProvider).value;
    final remotePeriodQuery = (
      from: _selectedPeriod.from,
      to: _selectedPeriod.to,
    );
    final remotePeriodAsync = ref.watch(
      remoteTaxPeriodProvider(remotePeriodQuery),
    );
    final paramsAsync = ref.watch(taxParamsProvider);
    final calculations = {
      for (final sector in TaxSector.values)
        sector: ref.watch(
          taxProvider((
            sector: sector,
            from: _selectedPeriod.from,
            to: _selectedPeriod.to,
          )),
        ),
    };

    return Scaffold(
      appBar: AppBar(
        leading: const AppBackButton(),
        titleSpacing: 4,
        titleTextStyle: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.onPrimary,
        ),
        title: const Text('Thuế tạm tính'),
      ),
      bottomNavigationBar: widget.showBottomNav
          ? const AppBottomNavBar(selectedIndex: 1)
          : null,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.padding,
                AppSpacing.padding,
                0,
                AppSpacing.padding,
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<_TaxPeriod>(
                  segments: [
                    for (final period in _TaxPeriod.values)
                      ButtonSegment(value: period, label: Text(period.label)),
                  ],
                  selected: {_selectedPeriod},
                  showSelectedIcon: false,
                  onSelectionChanged: (selection) {
                    setState(() => _selectedPeriod = selection.first);
                  },
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.padding,
                ),
                child: TextButton.icon(
                  onPressed: () => context.push(AppRoutes.taxReturnDraft),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Xem tờ khai nháp & Chốt kỳ'),
                ),
              ),
            ),
            Expanded(
              child: _buildPeriodContent(
                calculations,
                profile,
                paramsAsync.value ?? TaxParams.offlineFallback,
                remotePeriodAsync.value,
                remotePeriodAsync.error,
                remotePeriodAsync.isLoading,
                () {
                  ref.invalidate(remoteTaxPeriodsProvider);
                  ref.invalidate(
                    remoteTaxPeriodProvider(remotePeriodQuery),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeriodContent(
    Map<TaxSector, AsyncValue<TaxCalculation>> calculations,
    BusinessProfile? profile,
    TaxParams params,
    TaxPeriodResult? remotePeriod,
    Object? remotePeriodError,
    bool isRemoteRefreshing,
    VoidCallback onRefreshRemotePeriod,
  ) {
    if (calculations.values.any((value) => value.hasError)) {
      final error = calculations.values.firstWhere((value) => value.hasError);
      return ErrorState(
        message: error.error.toString(),
        onRetry: () {
          ref.invalidate(taxParamsProvider);
          for (final sector in TaxSector.values) {
            ref.invalidate(
              taxProvider((
                sector: sector,
                from: _selectedPeriod.from,
                to: _selectedPeriod.to,
              )),
            );
          }
        },
      );
    }

    if (calculations.values.any((value) => value.isLoading)) {
      return const Center(child: CircularProgressIndicator());
    }

    final data = {
      for (final entry in calculations.entries)
        entry.key: entry.value.requireValue,
    };
    if (remotePeriod == null &&
        data.values.every(
          (calculation) =>
              calculation.annualRevenue == 0 && calculation.totalExpense == 0,
        )) {
      return const EmptyState(
        title: 'Chưa có dữ liệu thuế',
        message: 'Chưa có doanh thu hoặc chi phí trong kỳ đã chọn.',
      );
    }

    final totalRevenue = data.values.fold<int>(
      0,
      (total, calculation) => total + calculation.annualRevenue,
    );
    final totalExpense = data.values.fold<int>(
      0,
      (total, calculation) => total + calculation.totalExpense,
    );
    final revenueRatioTax = _sumOptional(
      data.values.map((calculation) => calculation.tncnCach1),
    );
    final totalGtgt = data.values.fold<int>(
      0,
      (total, calculation) => total + calculation.gtgt,
    );
    final totalProfitTax = data.values.fold<int>(
      0,
      (total, calculation) => total + calculation.tncnLoiNhuan,
    );

    final orderedSectors = [
      if (profile != null) profile.primarySector,
      for (final sector in TaxSector.values)
        if (profile == null || sector != profile.primarySector) sector,
    ];
    final activeSectors = orderedSectors.where((sector) {
      final calc = data[sector]!;
      return calc.annualRevenue > 0 ||
          calc.totalExpense > 0 ||
          profile?.primarySector == sector;
    }).toList();
    final inactiveSectors = orderedSectors
        .where((sector) => !activeSectors.contains(sector))
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.padding,
        0,
        AppSpacing.padding,
        AppSpacing.padding,
      ),
      children: [
        _LegalStatusBar(params: params, remotePeriod: remotePeriod),
        if (remotePeriodError != null) ...[
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Không tải được kỳ thuế từ máy chủ. Số liệu bên dưới vẫn là bản nháp tính trên thiết bị.',
                ),
                TextButton.icon(
                  onPressed: onRefreshRemotePeriod,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Thử tải lại kỳ thuế'),
                ),
              ],
            ),
          ),
        ],
        if (remotePeriod != null) ...[
          const SizedBox(height: AppSpacing.padding),
          _ServerTaxPeriodCard(
            period: remotePeriod,
            isRefreshing: isRemoteRefreshing,
            onRefresh: onRefreshRemotePeriod,
          ),
        ],
        const SizedBox(height: 12),
        if (profile != null) ...[
          _BusinessProfileBanner(profile: profile),
          const SizedBox(height: AppSpacing.padding),
        ],
        _ThresholdProgressCard(
          totalRevenue: totalRevenue,
          totalExpense: totalExpense,
          params: params,
        ),
        const SizedBox(height: AppSpacing.padding),
        _OverviewCard(
          totalRevenue: totalRevenue,
          gtgt: totalGtgt,
          tncnCach1: revenueRatioTax,
          tncnLoiNhuan: totalProfitTax,
          params: params,
        ),
        const SizedBox(height: AppSpacing.padding),
        const Text('Chi tiết theo ngành nghề', style: AppTypography.titleSmall),
        const SizedBox(height: 12),
        for (final sector in activeSectors) ...[
          _SectorCard(
            sector: sector,
            rate: params.rateFor(sector),
            calculation: data[sector]!,
            isPrimary: profile?.primarySector == sector,
          ),
          const SizedBox(height: 12),
        ],
        if (inactiveSectors.isNotEmpty) ...[
          AppCard(
            padding: EdgeInsets.zero,
            child: ExpansionTile(
              title: Text(
                'Nhóm ngành khác chưa phát sinh (${inactiveSectors.length})',
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              children: [
                for (final sector in inactiveSectors)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _SectorCard(
                      sector: sector,
                      rate: params.rateFor(sector),
                      calculation: data[sector]!,
                      isPrimary: false,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Text(
          'Số liệu ước tính dựa trên dữ liệu sổ thu chi đã ghi nhận.',
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _LegalStatusBar extends StatelessWidget {
  const _LegalStatusBar({required this.params, required this.remotePeriod});

  final TaxParams params;
  final TaxPeriodResult? remotePeriod;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (params.isDraftUnverified)
          const _StatusPill(
            icon: Icons.info_outline,
            label: 'Tạm tính, chưa xác minh',
            backgroundColor: AppColors.warningContainer,
            foregroundColor: AppColors.warning,
          ),
        if (remotePeriod != null)
          _StatusPill(
            icon: Icons.cloud_done_outlined,
            label: 'Đồng bộ từ máy chủ',
            backgroundColor: AppColors.success.withValues(alpha: 0.12),
            foregroundColor: AppColors.success,
          ),
        if (remotePeriod == null || params.isOfflineFallback)
          const _StatusPill(
            icon: Icons.cloud_off_outlined,
            label: 'Ước tính offline',
            backgroundColor: AppColors.background,
            foregroundColor: AppColors.textSecondary,
          ),
        _StatusPill(
          icon: Icons.tune_outlined,
          label: 'Tham số ${params.version}',
          backgroundColor: AppColors.primaryContainer,
          foregroundColor: AppColors.primary,
        ),
      ],
    );
  }
}

class _ServerTaxPeriodCard extends StatelessWidget {
  const _ServerTaxPeriodCard({
    required this.period,
    required this.isRefreshing,
    required this.onRefresh,
  });

  final TaxPeriodResult period;
  final bool isRefreshing;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final methodLabel = switch (period.method) {
      PitMethodApi.PROFIT_15 => 'Theo lợi nhuận 15%',
      PitMethodApi.RATIO_REVENUE => 'Tỷ lệ phần vượt',
      null => null,
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Kỳ thuế trên máy chủ (${period.label})',
            style: AppTypography.titleSmall,
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: period.isLocked
                  ? AppColors.success.withValues(alpha: 0.12)
                  : AppColors.background,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              period.isLocked ? 'Đã chốt' : 'Đang mở (DRAFT)',
              style: AppTypography.bodySmall.copyWith(
                color: period.isLocked
                    ? AppColors.success
                    : AppColors.textSecondary,
              ),
            ),
          ),
          if (methodLabel != null) ...[
            const SizedBox(height: 8),
            Text(methodLabel, style: AppTypography.bodyMedium),
          ],
          const SizedBox(height: 8),
          _DetailLine(label: 'Doanh thu ghi nhận', amount: period.revenueVnd),
          _DetailLine(label: 'Thuế GTGT', amount: period.vatVnd),
          _DetailLine(label: 'Thuế TNCN', amount: period.pitVnd),
          _DetailLine(label: 'Tổng thuế theo kỳ', amount: period.totalTaxVnd),
          if (!period.isLocked) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: isRefreshing ? null : onRefresh,
              icon: isRefreshing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              label: const Text('Làm mới kỳ trên máy chủ'),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: foregroundColor),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTypography.bodySmall.copyWith(
              color: foregroundColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _BusinessProfileBanner extends StatelessWidget {
  const _BusinessProfileBanner({required this.profile});

  final BusinessProfile profile;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          const Icon(Icons.verified_user_outlined, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(profile.businessName, style: AppTypography.titleSmall),
                const SizedBox(height: 2),
                Text(
                  'MST: ${profile.taxCode} • Ngành chính: ${_sectorLabel(profile.primarySector)}',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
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

class _ThresholdProgressCard extends StatelessWidget {
  const _ThresholdProgressCard({
    required this.totalRevenue,
    required this.totalExpense,
    required this.params,
  });

  final int totalRevenue;
  final int totalExpense;
  final TaxParams params;

  @override
  Widget build(BuildContext context) {
    final exemptLimit = params.exemptThresholdVnd;
    final tier2Limit = params.method1MaxThresholdVnd;
    final tier3Limit = params.tier3ThresholdVnd;

    final ratio = exemptLimit > 0 ? totalRevenue / exemptLimit : 1.0;
    final isExempt = totalRevenue <= exemptLimit;
    final isNearThreshold = isExempt && ratio >= 0.8;

    final Color statusColor;
    final String statusTitle;
    final String statusSubtitle;

    if (!isExempt) {
      statusColor = AppColors.error;
      final overAmount = totalRevenue - exemptLimit;
      statusTitle = 'Đã vượt ngưỡng miễn thuế';
      statusSubtitle =
          'Vượt ${MoneyFormat.format(overAmount)} so với ngưỡng ${MoneyFormat.format(exemptLimit)}.';
    } else if (isNearThreshold) {
      statusColor = AppColors.warning;
      final remaining = exemptLimit - totalRevenue;
      statusTitle = 'Sắp chạm ngưỡng chịu thuế';
      statusSubtitle = remaining == 0
          ? 'Đang ở mức tối đa miễn thuế (cận trên thuộc khung miễn thuế).'
          : 'Còn cách ngưỡng chịu thuế ${MoneyFormat.format(remaining)}.';
    } else {
      statusColor = AppColors.primary;
      final remaining = exemptLimit - totalRevenue;
      statusTitle = 'Đang được miễn thuế GTGT & TNCN';
      statusSubtitle =
          'Còn cách ngưỡng chịu thuế ${MoneyFormat.format(remaining)}.';
    }

    final int nextBracketTarget;
    final String bracketLabel;
    if (isExempt) {
      nextBracketTarget = exemptLimit;
      bracketLabel =
          'Ngưỡng miễn thuế BR-06: ${MoneyFormat.format(exemptLimit)}';
    } else if (totalRevenue <= tier2Limit) {
      nextBracketTarget = tier2Limit;
      bracketLabel =
          'Khung > 1–3 tỷ (Mốc chuyển phương pháp: ${MoneyFormat.format(tier2Limit)})';
    } else if (totalRevenue <= tier3Limit) {
      nextBracketTarget = tier3Limit;
      bracketLabel =
          'Khung > 3–50 tỷ (Bắt buộc tính TNCN theo lợi nhuận ${params.tier2ProfitRatePercent.toInt()}%)';
    } else {
      nextBracketTarget = totalRevenue;
      bracketLabel =
          'Khung > 50 tỷ (Tính TNCN theo lợi nhuận ${params.tier3ProfitRatePercent.toInt()}%)';
    }

    final progressValue = nextBracketTarget > 0
        ? (totalRevenue / nextBracketTarget).clamp(0.0, 1.0)
        : 0.0;
    final percentLabel = '${(progressValue * 100).toStringAsFixed(0)}%';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isExempt ? Icons.shield_outlined : Icons.warning_amber_rounded,
                color: statusColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  statusTitle,
                  style: AppTypography.titleSmall.copyWith(color: statusColor),
                ),
              ),
              Text(
                percentLabel,
                style: AppTypography.labelLarge.copyWith(color: statusColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            statusSubtitle,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progressValue,
              minHeight: 10,
              backgroundColor: AppColors.background,
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            bracketLabel,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const Divider(height: 20),
          _DetailLine(label: 'Tổng doanh thu kỳ', amount: totalRevenue),
          _DetailLine(label: 'Tổng chi phí hợp lệ', amount: totalExpense),
        ],
      ),
    );
  }
}

int? _sumOptional(Iterable<int?> values) {
  var total = 0;
  for (final value in values) {
    if (value == null) return null;
    total += value;
  }
  return total;
}

String _sectorLabel(TaxSector sector) => switch (sector) {
  TaxSector.GOODS_DISTRIBUTION => 'Phân phối, cung cấp hàng hóa',
  TaxSector.SERVICE => 'Dịch vụ',
  TaxSector.PRODUCTION_TRANSPORT => 'Sản xuất, vận tải, ăn uống',
  TaxSector.RENTAL_AGENT => 'Cho thuê tài sản, đại lý',
  TaxSector.DIGITAL_CONTENT => 'Nội dung thông tin số',
  TaxSector.OTHER => 'Hoạt động kinh doanh khác',
};

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.totalRevenue,
    required this.gtgt,
    required this.tncnCach1,
    required this.tncnLoiNhuan,
    required this.params,
  });

  final int totalRevenue;
  final int gtgt;
  final int? tncnCach1;
  final int tncnLoiNhuan;
  final TaxParams params;

  @override
  Widget build(BuildContext context) {
    final isOverExempt = totalRevenue > params.exemptThresholdVnd;
    final total1 = tncnCach1 == null ? null : gtgt + tncnCach1!;
    final total2 = gtgt + tncnLoiNhuan;

    String? badgeMethod1;
    String? badgeMethod2;

    if (isOverExempt) {
      if (total1 == null) {
        badgeMethod2 = 'Bắt buộc áp dụng (> 3 tỷ)';
      } else if (total1 < total2) {
        badgeMethod1 =
            'Phương pháp có lợi hơn • Tiết kiệm ${MoneyFormat.format(total2 - total1)}';
      } else if (total2 < total1) {
        badgeMethod2 =
            'Phương pháp có lợi hơn • Tiết kiệm ${MoneyFormat.format(total1 - total2)}';
      } else {
        badgeMethod1 = 'Hai phương pháp tương đương';
      }
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Tổng số thuế tạm tính', style: AppTypography.titleSmall),
          const SizedBox(height: AppSpacing.padding),
          _TaxMethodTotal(
            title: 'Thuế tính theo tỷ lệ phần vượt',
            gtgt: gtgt,
            tncn: tncnCach1,
            recommendationBadge: badgeMethod1,
            isRecommended: badgeMethod1 != null,
          ),
          const Divider(height: 24),
          _TaxMethodTotal(
            title: 'Thuế tính theo lợi nhuận',
            gtgt: gtgt,
            tncn: tncnLoiNhuan,
            recommendationBadge: badgeMethod2,
            isRecommended: badgeMethod2 != null,
          ),
        ],
      ),
    );
  }
}

class _TaxMethodTotal extends StatelessWidget {
  const _TaxMethodTotal({
    required this.title,
    required this.gtgt,
    required this.tncn,
    this.recommendationBadge,
    this.isRecommended = false,
  });

  final String title;
  final int gtgt;
  final int? tncn;
  final String? recommendationBadge;
  final bool isRecommended;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: isRecommended ? const EdgeInsets.all(12) : EdgeInsets.zero,
      decoration: isRecommended
          ? BoxDecoration(
              color: AppColors.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(AppSpacing.radius),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.35),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTypography.bodyMedium.copyWith(
              fontWeight: isRecommended ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          if (recommendationBadge != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                recommendationBadge!,
                style: AppTypography.bodySmall.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          _DetailLine(label: 'Thuế GTGT', amount: gtgt),
          const SizedBox(height: 4),
          _DetailLine(label: 'Thuế TNCN', amount: tncn),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tổng cộng',
                  style: AppTypography.titleSmall.copyWith(
                    color: AppColors.primary,
                  ),
                ),
              ),
              Text(
                tncn == null
                    ? 'Không áp dụng'
                    : MoneyFormat.format(gtgt + tncn!),
                style: AppTypography.titleSmall.copyWith(
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectorCard extends StatelessWidget {
  const _SectorCard({
    required this.sector,
    required this.rate,
    required this.calculation,
    this.isPrimary = false,
  });

  final TaxSector sector;
  final SectorTaxRate rate;
  final TaxCalculation calculation;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_sectorLabel(sector), style: AppTypography.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      'Thuế suất: GTGT ${rate.formattedVat} • TNCN ${rate.formattedPit}',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (isPrimary)
                Chip(
                  label: const Text('Ngành chính'),
                  visualDensity: VisualDensity.compact,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.primaryContainer,
                ),
            ],
          ),
          const SizedBox(height: 12),
          _DetailLine(label: 'Doanh thu', amount: calculation.annualRevenue),
          _DetailLine(label: 'Chi phí', amount: calculation.totalExpense),
          const Divider(height: 24),
          _DetailLine(label: 'Thuế GTGT', amount: calculation.gtgt),
          _DetailLine(
            label: 'TNCN theo tỷ lệ phần vượt',
            amount: calculation.tncnCach1,
          ),
          _DetailLine(
            label: 'TNCN theo lợi nhuận',
            amount: calculation.tncnLoiNhuan,
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.label, required this.amount});

  final String label;
  final int? amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Text(
            amount == null ? 'Không áp dụng' : MoneyFormat.format(amount!),
            style: AppTypography.bodyMedium,
          ),
        ],
      ),
    );
  }
}
