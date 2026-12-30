import 'dart:async';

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
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/ledger/presentation/widgets/expense_tax_details_sheet.dart';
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
import 'package:uuid/uuid.dart';

const String kTaxDemoDisclaimer =
    'Tạm tính, chưa xác minh — không dùng để nộp thuế.';

enum _TaxPeriod {
  quarter1('Quý 1', '2026-Q1', 1, 3),
  quarter2('Quý 2', '2026-Q2', 4, 6),
  quarter3('Quý 3', '2026-Q3', 7, 9),
  quarter4('Quý 4', '2026-Q4', 10, 12),
  year('Cả năm 2026', '2026', 1, 12);

  const _TaxPeriod(this.label, this.apiLabel, this.startMonth, this.endMonth);

  final String label;
  final String apiLabel;
  final int startMonth;
  final int endMonth;

  DateTime get from => DateTime(2026, startMonth, 1);
  DateTime get to => DateTime(2026, endMonth + 1, 0);

  static _TaxPeriod defaultQuarterFor(DateTime date) {
    final quarter = ((date.month - 1) ~/ 3) + 1;
    return switch (quarter) {
      1 => _TaxPeriod.quarter1,
      2 => _TaxPeriod.quarter2,
      3 => _TaxPeriod.quarter3,
      _ => _TaxPeriod.quarter4,
    };
  }

  static _TaxPeriod? tryFromApiLabel(String label) {
    final normalized = label.trim().toUpperCase();
    for (final item in _TaxPeriod.values) {
      if (item.apiLabel.toUpperCase() == normalized) return item;
    }
    if (normalized.endsWith('Q1')) return _TaxPeriod.quarter1;
    if (normalized.endsWith('Q2')) return _TaxPeriod.quarter2;
    if (normalized.endsWith('Q3')) return _TaxPeriod.quarter3;
    if (normalized.endsWith('Q4')) return _TaxPeriod.quarter4;
    return null;
  }
}

class TaxScreen extends ConsumerStatefulWidget {
  const TaxScreen({super.key, this.showBottomNav = true, this.initialDate});

  final bool showBottomNav;
  final DateTime? initialDate;

  @override
  ConsumerState<TaxScreen> createState() => _TaxScreenState();
}

class _TaxScreenState extends ConsumerState<TaxScreen> {
  static const Uuid _uuid = Uuid();

  late _TaxPeriod _selectedPeriod;
  String? _selectedRemotePeriodId;
  SandboxPitMethod _selectedMethod = SandboxPitMethod.RATIO;
  bool _didInitMethodFromProfile = false;
  bool _isConfirming = false;
  final Map<String, String> _pendingConfirmKeys = {};

  DateTime _effectiveNow() => widget.initialDate ?? DateTime.now();

  TaxPeriodResult? _resolveRemotePeriod(List<TaxPeriodResult>? periods) {
    if (periods == null || periods.isEmpty) return null;
    if (_selectedRemotePeriodId != null) {
      for (final item in periods) {
        if (item.id == _selectedRemotePeriodId) return item;
      }
    }
    // Ưu tiên khớp đúng mốc quý/năm đang chọn trên giao diện.
    final fromIso = _formatIsoDate(_selectedPeriod.from);
    final toIso = _formatIsoDate(_selectedPeriod.to);
    for (final item in periods) {
      if (item.startDate == fromIso && item.endDate == toIso) {
        return item;
      }
    }
    // Nếu DB không có mốc 2026 cố định (vd: hộ >50 tỷ khai theo tháng hoặc năm khác),
    // chọn kỳ hiện hành phù hợp nhất trên máy chủ.
    final todayIso = _formatIsoDate(_effectiveNow());
    final activeMonthlyOrQuarterly = periods
        .where(
          (item) =>
              item.startDate.compareTo(todayIso) <= 0 &&
              item.endDate.compareTo(todayIso) >= 0 &&
              !(item.startDate.endsWith('-01-01') &&
                  item.endDate.endsWith('-12-31')),
        )
        .toList(growable: false);
    if (activeMonthlyOrQuarterly.isNotEmpty) {
      return activeMonthlyOrQuarterly.first;
    }
    return periods.last;
  }

  DateTime _periodStartOf(TaxPeriodResult? remotePeriod) {
    if (remotePeriod != null) {
      final parsed = DateTime.tryParse(remotePeriod.startDate);
      if (parsed != null) return parsed;
    }
    return _selectedPeriod.from;
  }

  DateTime _periodEndOf(TaxPeriodResult? remotePeriod) {
    if (remotePeriod != null) {
      final parsed = DateTime.tryParse(remotePeriod.endDate);
      if (parsed != null) return parsed;
    }
    return _selectedPeriod.to;
  }

  static String _formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static bool _isWholeYearPeriod(TaxPeriodResult? period, _TaxPeriod fallback) {
    if (period != null) {
      return period.startDate.endsWith('-01-01') &&
          period.endDate.endsWith('-12-31');
    }
    return fallback == _TaxPeriod.year;
  }

  String? _confirmBlockedReason(
    TaxPeriodResult? period,
    TaxDemoCalculationResult demoResult,
  ) {
    final calc = demoResult.calculation;
    if (calc.annualPitSettlement) {
      return 'Quyết toán TNCN năm là bản xuất nháp tổng hợp từ các kỳ đã chốt, không cần chốt lại.';
    }
    final isWholeYear = _isWholeYearPeriod(period, _selectedPeriod);
    if (calc.bracketCode == 'B0' &&
        !calc.vatThresholdCrossedBeforePeriod &&
        !isWholeYear) {
      return 'Hộ doanh thu từ 1 tỷ trở xuống kê khai theo năm, không chốt lẻ từng quý.';
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    // Mặc định xem theo QUÝ (hộ đến 50 tỷ) để tránh lỗi 422 khi gọi cả năm với RATIO.
    _selectedPeriod = _TaxPeriod.defaultQuarterFor(
      widget.initialDate ?? DateTime.now(),
    );
  }

  void _syncMethodFromProfile(BusinessProfile? profile) {
    if (_didInitMethodFromProfile || profile == null) return;
    _didInitMethodFromProfile = true;
    if (profile.taxMethod == 'PROFIT_BASED') {
      _selectedMethod = SandboxPitMethod.INCOME;
    }
  }

  void _refreshServerTax([TaxPeriodResult? activePeriod]) {
    final from = _periodStartOf(activePeriod);
    final to = _periodEndOf(activePeriod);
    ref.invalidate(remoteTaxPeriodsProvider);
    ref.invalidate(remoteTaxPeriodProvider((from: from, to: to)));
    ref.invalidate(
      demoTaxCalculationProvider((
        from: from,
        to: to,
        pitMethod: _selectedMethod,
      )),
    );
    if (activePeriod != null) {
      ref.invalidate(
        demoTaxCalculationByIdProvider((
          periodId: activePeriod.id,
          pitMethod: _selectedMethod,
        )),
      );
    }
  }

  Future<void> _confirmDemoPeriod(
    TaxPeriodResult period,
    TaxDemoCalculationResult demoResult, {
    bool acceptExcludedExpenses = false,
  }) async {
    if (_isConfirming || period.isClosedForDemo) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          acceptExcludedExpenses
              ? 'Chấp nhận loại trừ chi phí & Chốt kỳ'
              : 'Chốt kỳ tạm tính (${period.label})',
        ),
        content: Text(
          acceptExcludedExpenses
              ? 'Một số khoản chi phí đang thiếu chứng từ sẽ bị loại khỏi chi phí được trừ. '
                    'Bạn có thể bấm Hủy để bổ sung chứng từ ngay trên màn hình này, hoặc tiếp tục chốt kỳ tạm tính với số liệu hiện tại. ($kTaxDemoDisclaimer)'
              : 'Chốt kỳ tạm tính sẽ khóa số liệu kỳ ${period.label} để tính tiếp các kỳ sau. '
                    '$kTaxDemoDisclaimer',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Chốt kỳ tạm tính'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final keyFingerprint =
        '${period.id}|${_selectedMethod.name}|$acceptExcludedExpenses';
    final idempotencyKey = _pendingConfirmKeys.putIfAbsent(
      keyFingerprint,
      _uuid.v4,
    );

    setState(() => _isConfirming = true);
    try {
      await ref
          .read(taxPeriodRepositoryProvider)
          .confirmDemoPeriod(
            periodId: period.id,
            pitMethod: _selectedMethod,
            sourceRevision: demoResult.sourceRevision,
            acceptExcludedExpenses: acceptExcludedExpenses,
            idempotencyKey: idempotencyKey,
          );
      _pendingConfirmKeys.remove(keyFingerprint);
      if (!mounted) return;
      _refreshServerTax(period);
      _showSnack('Đã chốt kỳ tạm tính ${period.label}.');
    } on TaxPeriodRepositoryException catch (error) {
      if (!mounted) return;
      if (error.isExpenseReviewRequired && !acceptExcludedExpenses) {
        setState(() => _isConfirming = false);
        await _confirmDemoPeriod(
          period,
          demoResult,
          acceptExcludedExpenses: true,
        );
        return;
      }
      _showSnack(error.message);
    } catch (error) {
      if (!mounted) return;
      _showSnack('Không thể chốt kỳ tạm tính: $error');
    } finally {
      if (mounted) setState(() => _isConfirming = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openExpenseTaxDetails(
    TaxExcludedExpense item,
    TaxPeriodResult? activePeriod,
  ) async {
    if (item.id.trim().isEmpty) return;
    final updated = await ExpenseTaxDetailsSheet.show(
      context,
      expenseId: item.id,
      expenseTitle: _expenseReasonLabel(item.reason),
      amountVnd: item.amountVnd,
    );
    if (updated == true && mounted) {
      _refreshServerTax(activePeriod);
      _showSnack('Đã cập nhật chứng từ chi phí.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(businessProfileNotifierProvider).value;
    _syncMethodFromProfile(profile);

    final remotePeriodsAsync = ref.watch(remoteTaxPeriodsProvider);
    final remotePeriods = remotePeriodsAsync.value;
    final activeRemotePeriod = _resolveRemotePeriod(remotePeriods);
    final effectiveFrom = _periodStartOf(activeRemotePeriod);
    final effectiveTo = _periodEndOf(activeRemotePeriod);

    final AsyncValue<TaxDemoCalculationResult?> demoCalcAsync =
        activeRemotePeriod != null
        ? ref
              .watch(
                demoTaxCalculationByIdProvider((
                  periodId: activeRemotePeriod.id,
                  pitMethod: _selectedMethod,
                )),
              )
              .whenData((value) => value)
        : const AsyncData<TaxDemoCalculationResult?>(null);
    final paramsAsync = ref.watch(taxParamsProvider);
    final offlineCalculations = {
      for (final sector in TaxSector.values)
        sector: ref.watch(
          taxProvider((sector: sector, from: effectiveFrom, to: effectiveTo)),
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
                AppSpacing.padding,
                8,
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: remotePeriods != null && remotePeriods.isNotEmpty
                    ? Row(
                        children: [
                          for (var i = 0; i < remotePeriods.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            ChoiceChip(
                              label: Text(
                                remotePeriods[i].isClosedForDemo
                                    ? '${remotePeriods[i].label} ✓'
                                    : remotePeriods[i].label,
                              ),
                              selected:
                                  remotePeriods[i].id == activeRemotePeriod?.id,
                              onSelected: (_) => setState(() {
                                _selectedRemotePeriodId = remotePeriods[i].id;
                                final preset = _TaxPeriod.tryFromApiLabel(
                                  remotePeriods[i].label,
                                );
                                if (preset != null) _selectedPeriod = preset;
                              }),
                            ),
                          ],
                        ],
                      )
                    : SegmentedButton<_TaxPeriod>(
                        segments: [
                          for (final period in _TaxPeriod.values)
                            ButtonSegment(
                              value: period,
                              label: Text(period.label),
                            ),
                        ],
                        selected: {_selectedPeriod},
                        showSelectedIcon: false,
                        onSelectionChanged: (selection) {
                          setState(() {
                            _selectedPeriod = selection.first;
                            _selectedRemotePeriodId = null;
                          });
                        },
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.padding,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<SandboxPitMethod>(
                      segments: const [
                        ButtonSegment(
                          value: SandboxPitMethod.RATIO,
                          label: Text('Theo tỷ lệ'),
                        ),
                        ButtonSegment(
                          value: SandboxPitMethod.INCOME,
                          label: Text('Theo thu nhập'),
                        ),
                      ],
                      selected: {_selectedMethod},
                      showSelectedIcon: false,
                      onSelectionChanged: (selection) {
                        setState(() => _selectedMethod = selection.first);
                      },
                    ),
                  ),
                ],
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
              child: _buildBody(
                profile: profile,
                params: paramsAsync.value ?? TaxParams.offlineFallback,
                remotePeriodsAsync: remotePeriodsAsync,
                activeRemotePeriod: activeRemotePeriod,
                demoCalcAsync: demoCalcAsync,
                offlineCalculations: offlineCalculations,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody({
    required BusinessProfile? profile,
    required TaxParams params,
    required AsyncValue<List<TaxPeriodResult>> remotePeriodsAsync,
    required TaxPeriodResult? activeRemotePeriod,
    required AsyncValue<TaxDemoCalculationResult?> demoCalcAsync,
    required Map<TaxSector, AsyncValue<TaxCalculation>> offlineCalculations,
  }) {
    final demoResult = demoCalcAsync.value;

    // 1. Có số liệu chính xác từ Backend sandbox (#92) -> ưu tiên hiển thị 100% số từ máy chủ.
    if (demoResult != null) {
      return _buildServerDemoBody(
        profile: profile,
        params: params,
        period: activeRemotePeriod,
        demoResult: demoResult,
        isRefreshing: demoCalcAsync.isLoading || remotePeriodsAsync.isLoading,
      );
    }

    // 2. Đang tải số từ máy chủ (khi kỳ máy chủ có tồn tại hoặc chưa load xong danh sách kỳ).
    if (remotePeriodsAsync.isLoading ||
        (activeRemotePeriod != null && demoCalcAsync.isLoading)) {
      return const Center(child: CircularProgressIndicator());
    }

    // 3. Backend trả lỗi nghiệp vụ cụ thể (409 TAX_INPUT_UNAVAILABLE, 422, 403...) -> hiển thị rõ ràng!
    if (demoCalcAsync.hasError) {
      final error = demoCalcAsync.error;
      if (error is TaxPeriodRepositoryException && !error.isNetworkError) {
        return _buildServerBusinessErrorBody(
          profile: profile,
          params: params,
          periods: remotePeriodsAsync.value ?? const [],
          period: activeRemotePeriod,
          error: error,
        );
      }
    }

    // 4. Fallback ngoại tuyến khi không gọi được máy chủ hoặc chưa có kỳ trên máy chủ.
    return _buildOfflineFallbackBody(
      profile: profile,
      params: params,
      activePeriod: activeRemotePeriod,
      serverError: remotePeriodsAsync.error ?? demoCalcAsync.error,
      calculations: offlineCalculations,
    );
  }

  Widget _buildServerDemoBody({
    required BusinessProfile? profile,
    required TaxParams params,
    required TaxPeriodResult? period,
    required TaxDemoCalculationResult demoResult,
    required bool isRefreshing,
  }) {
    final calc = demoResult.calculation;
    final review = demoResult.expenseReview;
    final versionLabel = calc.parameterVersion.isNotEmpty
        ? calc.parameterVersion
        : params.version;
    final confirmBlockedReason = _confirmBlockedReason(period, demoResult);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.padding,
        0,
        AppSpacing.padding,
        AppSpacing.padding,
      ),
      children: [
        _LegalStatusBar(
          versionLabel: versionLabel,
          isServerSynced: true,
          isOfflineFallback: false,
        ),
        const SizedBox(height: 12),
        const _DemoDisclaimerBanner(),
        if (profile != null) ...[
          const SizedBox(height: 12),
          _BusinessProfileBanner(profile: profile),
        ],
        const SizedBox(height: AppSpacing.padding),
        _ServerDemoResultCard(
          periodLabel: period?.label ?? _selectedPeriod.label,
          period: period,
          demoResult: demoResult,
          selectedMethod: _selectedMethod,
          isRefreshing: isRefreshing,
          isConfirming: _isConfirming,
          confirmBlockedReason: confirmBlockedReason,
          onRefresh: () => _refreshServerTax(period),
          onConfirm:
              period != null &&
                  !period.isClosedForDemo &&
                  confirmBlockedReason == null
              ? () => unawaited(_confirmDemoPeriod(period, demoResult))
              : null,
        ),
        if (calc.revenueYtdVnd != null) ...[
          const SizedBox(height: AppSpacing.padding),
          _ThresholdProgressCard(
            totalRevenue: calc.revenueYtdVnd!,
            totalExpense: calc.eligibleExpenseYtdVnd,
            params: params,
            revenueLabel: 'Doanh thu lũy kế năm',
            expenseLabel: 'Chi phí hợp lệ lũy kế',
            bracketCode: calc.bracketCode,
          ),
        ],
        if (review != null && review.hasIssues) ...[
          const SizedBox(height: AppSpacing.padding),
          _ExpenseReviewCard(
            review: review,
            onUpdateExpenseDetails: (item) =>
                unawaited(_openExpenseTaxDetails(item, period)),
          ),
        ],
        if (calc.activityLines.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.padding),
          const Text(
            'Chi tiết theo nhóm ngành',
            style: AppTypography.titleSmall,
          ),
          const SizedBox(height: 12),
          for (final line in calc.activityLines) ...[
            _ServerSectorLineCard(line: line),
            const SizedBox(height: 12),
          ],
        ],
        Text(
          'Số liệu tổng hợp từ sổ thu chi đã ghi nhận. $kTaxDemoDisclaimer',
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildServerBusinessErrorBody({
    required BusinessProfile? profile,
    required TaxParams params,
    required List<TaxPeriodResult> periods,
    required TaxPeriodResult? period,
    required TaxPeriodRepositoryException error,
  }) {
    final missingLabels = error.missingPeriodLabels;
    final firstMissing = missingLabels.isNotEmpty ? missingLabels.first : null;
    TaxPeriodResult? targetRemotePeriod;
    if (firstMissing != null) {
      final normalized = firstMissing.trim().toUpperCase();
      for (final item in periods) {
        if (item.label.trim().toUpperCase() == normalized) {
          targetRemotePeriod = item;
          break;
        }
      }
    }
    final targetQuarter = firstMissing != null
        ? _TaxPeriod.tryFromApiLabel(firstMissing)
        : null;
    final isWholeYear = _isWholeYearPeriod(period, _selectedPeriod);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.padding,
        0,
        AppSpacing.padding,
        AppSpacing.padding,
      ),
      children: [
        _LegalStatusBar(
          versionLabel: params.version,
          isServerSynced: true,
          isOfflineFallback: false,
        ),
        const SizedBox(height: 12),
        const _DemoDisclaimerBanner(),
        const SizedBox(height: AppSpacing.padding),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error.isTaxInputUnavailable
                          ? 'Cần chốt kỳ trước để tính kỳ ${period?.label ?? _selectedPeriod.label}'
                          : 'Chưa thể tính thuế cho kỳ ${period?.label ?? _selectedPeriod.label}',
                      style: AppTypography.titleSmall.copyWith(
                        color: AppColors.error,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(error.message, style: AppTypography.bodyMedium),
              if (error.isTaxInputUnavailable && missingLabels.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Kỳ chưa chốt: ${missingLabels.join(', ')}',
                  style: AppTypography.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
              if (error.statusCode == 422 &&
                  isWholeYear &&
                  _selectedMethod == SandboxPitMethod.RATIO) ...[
                const SizedBox(height: 8),
                Text(
                  'Hộ vượt mốc 1 tỷ cần xem thuế theo từng quý hoặc chọn phương pháp Theo thu nhập khi quyết toán năm.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (targetRemotePeriod != null || targetQuarter != null)
                    FilledButton.icon(
                      onPressed: () => setState(() {
                        if (targetRemotePeriod != null) {
                          _selectedRemotePeriodId = targetRemotePeriod.id;
                        }
                        if (targetQuarter != null) {
                          _selectedPeriod = targetQuarter;
                        }
                      }),
                      icon: const Icon(Icons.arrow_forward),
                      label: Text('Chuyển sang kỳ $firstMissing'),
                    ),
                  if (error.statusCode == 422 &&
                      _selectedMethod == SandboxPitMethod.RATIO)
                    OutlinedButton(
                      onPressed: () => setState(
                        () => _selectedMethod = SandboxPitMethod.INCOME,
                      ),
                      child: const Text('Đổi sang Theo thu nhập'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _refreshServerTax(period),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Thử lại'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (profile != null) ...[
          const SizedBox(height: 12),
          _BusinessProfileBanner(profile: profile),
        ],
      ],
    );
  }

  Widget _buildOfflineFallbackBody({
    required BusinessProfile? profile,
    required TaxParams params,
    required TaxPeriodResult? activePeriod,
    required Object? serverError,
    required Map<TaxSector, AsyncValue<TaxCalculation>> calculations,
  }) {
    final from = _periodStartOf(activePeriod);
    final to = _periodEndOf(activePeriod);
    if (calculations.values.any((value) => value.hasError)) {
      final error = calculations.values.firstWhere((value) => value.hasError);
      return ErrorState(
        message: error.error.toString(),
        onRetry: () {
          _refreshServerTax(activePeriod);
          ref.invalidate(taxParamsProvider);
          for (final sector in TaxSector.values) {
            ref.invalidate(taxProvider((sector: sector, from: from, to: to)));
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
    if (data.values.every(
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
    final activeSectors = [
      for (final sector in TaxSector.values)
        if (data[sector]!.annualRevenue > 0 ||
            data[sector]!.totalExpense > 0 ||
            profile?.primarySector == sector)
          sector,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.padding,
        0,
        AppSpacing.padding,
        AppSpacing.padding,
      ),
      children: [
        _LegalStatusBar(
          versionLabel: params.version,
          isServerSynced: false,
          isOfflineFallback: true,
        ),
        const SizedBox(height: 12),
        const _DemoDisclaimerBanner(),
        if (serverError != null) ...[
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Chưa có kết nối mạng để tính thuế tự động. Số liệu bên dưới chỉ là ước tính trên thiết bị; vui lòng kết nối mạng để tính chính xác lũy kế nhiều ngành.',
                ),
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: () => _refreshServerTax(activePeriod),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Thử tải lại'),
                ),
              ],
            ),
          ),
        ],
        if (profile != null) ...[
          const SizedBox(height: 12),
          _BusinessProfileBanner(profile: profile),
        ],
        const SizedBox(height: AppSpacing.padding),
        _ThresholdProgressCard(
          totalRevenue: totalRevenue,
          totalExpense: totalExpense,
          params: params,
          revenueLabel: 'Tổng doanh thu kỳ (ngoại tuyến)',
          expenseLabel: 'Tổng chi phí kỳ (ngoại tuyến)',
        ),
        const SizedBox(height: AppSpacing.padding),
        const Text(
          'Phát sinh theo ngành nghề',
          style: AppTypography.titleSmall,
        ),
        const SizedBox(height: 12),
        for (final sector in activeSectors) ...[
          _OfflineSectorCard(
            sector: sector,
            rate: params.rateFor(sector),
            calculation: data[sector]!,
            isPrimary: profile?.primarySector == sector,
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _LegalStatusBar extends StatelessWidget {
  const _LegalStatusBar({
    required this.versionLabel,
    required this.isServerSynced,
    required this.isOfflineFallback,
  });

  final String versionLabel;
  final bool isServerSynced;
  final bool isOfflineFallback;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        const _StatusPill(
          icon: Icons.info_outline,
          label: 'Tạm tính, chưa xác minh',
          backgroundColor: AppColors.warningContainer,
          foregroundColor: AppColors.warning,
        ),
        if (isServerSynced)
          _StatusPill(
            icon: Icons.cloud_done_outlined,
            label: 'Đã đồng bộ',
            backgroundColor: AppColors.success.withValues(alpha: 0.12),
            foregroundColor: AppColors.success,
          ),
        if (isOfflineFallback)
          const _StatusPill(
            icon: Icons.cloud_off_outlined,
            label: 'Ước tính ngoại tuyến',
            backgroundColor: AppColors.background,
            foregroundColor: AppColors.textSecondary,
          ),
        _StatusPill(
          icon: Icons.tune_outlined,
          label: 'Quy tắc ${_formatRuleVersion(versionLabel)}',
          backgroundColor: AppColors.primaryContainer,
          foregroundColor: AppColors.primary,
        ),
      ],
    );
  }
}

class _DemoDisclaimerBanner extends StatelessWidget {
  const _DemoDisclaimerBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningContainer,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.warning,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              kTaxDemoDisclaimer,
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ServerDemoResultCard extends StatelessWidget {
  const _ServerDemoResultCard({
    required this.periodLabel,
    required this.period,
    required this.demoResult,
    required this.selectedMethod,
    required this.isRefreshing,
    required this.isConfirming,
    required this.onRefresh,
    required this.onConfirm,
    this.confirmBlockedReason,
  });

  final String periodLabel;
  final TaxPeriodResult? period;
  final TaxDemoCalculationResult demoResult;
  final SandboxPitMethod selectedMethod;
  final bool isRefreshing;
  final bool isConfirming;
  final String? confirmBlockedReason;
  final VoidCallback onRefresh;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final calc = demoResult.calculation;
    final isClosed =
        demoResult.isDemoConfirmed || (period?.isClosedForDemo ?? false);
    final methodLabel = switch (calc.pitMethod) {
      'INCOME' => SandboxPitMethod.INCOME.label,
      'RATIO' => SandboxPitMethod.RATIO.label,
      'NONE' => 'Miễn thuế (dưới ngưỡng 1 tỷ)',
      '' => 'Chưa có thông tin',
      _ => selectedMethod.label,
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Thuế phải nộp kỳ $periodLabel',
                  style: AppTypography.titleSmall,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isClosed
                      ? AppColors.success.withValues(alpha: 0.12)
                      : AppColors.primaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isClosed ? 'Đã chốt tạm' : 'Bản nháp',
                  style: AppTypography.bodySmall.copyWith(
                    color: isClosed ? AppColors.success : AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            calc.bracketCode != null && calc.bracketCode!.isNotEmpty
                ? 'Phương pháp: $methodLabel • Khung ${calc.bracketCode}'
                : 'Phương pháp: $methodLabel',
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          if (calc.annualPitSettlement) ...[
            const SizedBox(height: 4),
            Text(
              'Chế độ quyết toán TNCN năm trên các kỳ đã chốt.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const Divider(height: 20),
          _DetailLine(
            label: 'Thuế GTGT phải nộp kỳ này',
            amount: calc.vatDueVnd,
            nullText: 'Chưa xác định',
          ),
          _DetailLine(
            label: 'Thuế TNCN phải nộp kỳ này',
            amount: calc.pitDueVnd,
            nullText: '—',
          ),
          if ((calc.previouslyDeclaredVatVnd ?? 0) > 0 ||
              (calc.previouslyDeclaredPitVnd ?? 0) > 0) ...[
            const SizedBox(height: 4),
            if (calc.previouslyDeclaredVatVnd != null)
              _DetailLine(
                label: 'GTGT đã kê khai kỳ trước',
                amount: calc.previouslyDeclaredVatVnd,
              ),
            if (calc.previouslyDeclaredPitVnd != null)
              _DetailLine(
                label: 'TNCN đã kê khai kỳ trước',
                amount: calc.previouslyDeclaredPitVnd,
              ),
          ],
          const Divider(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Tổng thuế phải nộp kỳ này',
                  style: AppTypography.titleSmall.copyWith(
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                calc.totalDueVnd == null
                    ? 'Chưa có dữ liệu'
                    : MoneyFormat.format(calc.totalDueVnd!),
                style: AppTypography.titleSmall.copyWith(
                  color: calc.totalDueVnd == null
                      ? AppColors.textSecondary
                      : AppColors.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (onConfirm != null) ...[
            PrimaryButton(
              label: 'Chốt kỳ tạm tính',
              isLoading: isConfirming,
              onPressed: isConfirming ? null : onConfirm,
            ),
            const SizedBox(height: 8),
          ] else if (confirmBlockedReason != null && !isClosed) ...[
            Text(
              confirmBlockedReason!,
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: isRefreshing ? null : onRefresh,
            icon: isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            label: const Text('Cập nhật lại'),
          ),
        ],
      ),
    );
  }
}

class _ExpenseReviewCard extends StatelessWidget {
  const _ExpenseReviewCard({
    required this.review,
    required this.onUpdateExpenseDetails,
  });

  final TaxExpenseReview review;
  final ValueChanged<TaxExcludedExpense> onUpdateExpenseDetails;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fact_check_outlined,
                color: AppColors.warning,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Rà soát chứng từ chi phí',
                  style: AppTypography.titleSmall.copyWith(
                    color: AppColors.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (review.hasNoRecordedExpensesWarning)
            Text(
              'Chưa ghi nhận chi phí hợp lệ trong kỳ. Nếu tính theo thu nhập, nên bổ sung chi phí có chứng từ.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          if (review.needsInformationCount > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Có ${review.needsInformationCount} khoản chi phí thiếu chứng từ / cần bổ sung thông tin '
              '(tổng loại trừ: ${MoneyFormat.format(review.excludedExpenseTotalVnd)}).',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ] else if (review.excludedExpenses.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Có ${review.excludedExpenses.length} khoản chi phí không được trừ '
              '(tổng: ${MoneyFormat.format(review.excludedExpenseTotalVnd)}).',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ],
          if (review.excludedExpenses.isNotEmpty) ...[
            const Divider(height: 20),
            for (final item in review.excludedExpenses) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            _expenseReasonLabel(item.reason),
                            style: AppTypography.bodySmall.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          MoneyFormat.format(item.amountVnd),
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.error,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    if (item.needsInformation && item.id.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () => onUpdateExpenseDetails(item),
                          icon: const Icon(Icons.edit_document, size: 16),
                          label: const Text('Bổ sung chứng từ'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

String _expenseReasonLabel(String reason) {
  final normalized = reason.trim().toUpperCase();
  return switch (normalized) {
    'MISSING_DOCUMENTATION' ||
    'MISSING_DOCUMENT' ||
    'NO_DOCUMENT' => 'Thiếu hóa đơn / chứng từ hợp lệ',
    'CASH_AT_OR_ABOVE_NON_CASH_THRESHOLD' ||
    'CASH_OVER_LIMIT' ||
    'CASH_PAYMENT_OVER_5M' => 'Chi tiền mặt từ 5 triệu đồng trở lên',
    'NOT_BUSINESS_RELATED' ||
    'PERSONAL' ||
    'PERSONAL_EXPENSE' => 'Chi phí cá nhân / không phục vụ kinh doanh',
    'FINE' => 'Tiền phạt / vi phạm hành chính',
    'OWNER_MEMBER_SALARY' => 'Lương chủ hộ / thành viên',
    'NEEDS_INFORMATION' => 'Cần bổ sung thông tin chứng từ',
    _ => reason.trim().isEmpty ? 'Khoản chi cần rà soát chứng từ' : reason,
  };
}

class _ServerSectorLineCard extends StatelessWidget {
  const _ServerSectorLineCard({required this.line});

  final TaxSectorCalculation line;

  @override
  Widget build(BuildContext context) {
    final sector = TaxSector.tryFromCode(line.industryGroup);
    final label = sector != null ? _sectorLabel(sector) : line.industryGroup;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.titleSmall),
          const SizedBox(height: 8),
          if (line.periodRevenueVnd != null)
            _DetailLine(
              label: 'Doanh thu kỳ này',
              amount: line.periodRevenueVnd,
            ),
          if (line.revenueYtdVnd != null)
            _DetailLine(
              label: 'Doanh thu lũy kế năm',
              amount: line.revenueYtdVnd,
            ),
          if ((line.allocatedThresholdVnd ?? 0) > 0)
            _DetailLine(
              label: 'Ngưỡng miễn phân bổ',
              amount: line.allocatedThresholdVnd,
            ),
          if (line.vatPeriodVnd != null)
            _DetailLine(label: 'GTGT kỳ này', amount: line.vatPeriodVnd)
          else if (line.vatYtdVnd != null)
            _DetailLine(label: 'GTGT lũy kế', amount: line.vatYtdVnd),
          if (line.pitYtdVnd != null)
            _DetailLine(label: 'TNCN lũy kế', amount: line.pitYtdVnd),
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
    required this.revenueLabel,
    required this.expenseLabel,
    this.bracketCode,
  });

  final int totalRevenue;
  final int? totalExpense;
  final TaxParams params;
  final String revenueLabel;
  final String expenseLabel;
  final String? bracketCode;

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
      bracketLabel = 'Ngưỡng miễn thuế năm: ${MoneyFormat.format(exemptLimit)}';
    } else if (totalRevenue <= tier2Limit) {
      nextBracketTarget = tier2Limit;
      bracketLabel =
          'Khung > 1–3 tỷ (Mốc chuyển phương pháp: ${MoneyFormat.format(tier2Limit)})';
    } else if (totalRevenue <= tier3Limit) {
      nextBracketTarget = tier3Limit;
      bracketLabel =
          'Khung > 3–50 tỷ (Bắt buộc tính TNCN theo thu nhập ${params.tier2ProfitRatePercent.toInt()}%)';
    } else {
      nextBracketTarget = totalRevenue;
      bracketLabel =
          'Khung > 50 tỷ (Tính TNCN theo thu nhập ${params.tier3ProfitRatePercent.toInt()}%)';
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
                  bracketCode != null
                      ? '$statusTitle ($bracketCode)'
                      : statusTitle,
                  style: AppTypography.titleSmall.copyWith(color: statusColor),
                ),
              ),
              const SizedBox(width: 8),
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
          _DetailLine(label: revenueLabel, amount: totalRevenue),
          if (totalExpense != null)
            _DetailLine(label: expenseLabel, amount: totalExpense),
        ],
      ),
    );
  }
}

class _OfflineSectorCard extends StatelessWidget {
  const _OfflineSectorCard({
    required this.sector,
    required this.rate,
    required this.calculation,
    required this.isPrimary,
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
            children: [
              Expanded(
                child: Text(
                  _sectorLabel(sector),
                  style: AppTypography.titleSmall,
                ),
              ),
              if (isPrimary)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Ngành chính',
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Thuế suất: GTGT ${rate.formattedVat} • TNCN ${rate.formattedPit}',
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          _DetailLine(label: 'Doanh thu kỳ', amount: calculation.annualRevenue),
          _DetailLine(label: 'Chi phí kỳ', amount: calculation.totalExpense),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.label,
    required this.amount,
    this.nullText = 'Không áp dụng',
  });

  final String label;
  final int? amount;
  final String nullText;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: AppTypography.bodyMedium)),
          const SizedBox(width: 8),
          Text(
            amount == null ? nullText : MoneyFormat.format(amount!),
            style: AppTypography.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatRuleVersion(String raw) {
  final cleaned = raw.replaceAll(
    RegExp(r'[-_\s]?draft$', caseSensitive: false),
    '',
  );
  return cleaned.trim().isEmpty ? '2026' : cleaned.trim();
}

String _sectorLabel(TaxSector sector) => switch (sector) {
  TaxSector.GOODS_DISTRIBUTION => 'Phân phối, cung cấp hàng hóa',
  TaxSector.SERVICE => 'Dịch vụ',
  TaxSector.PRODUCTION_TRANSPORT => 'Sản xuất, vận tải, ăn uống',
  TaxSector.RENTAL_AGENT => 'Cho thuê tài sản, đại lý',
  TaxSector.DIGITAL_CONTENT => 'Nội dung thông tin số',
  TaxSector.OTHER => 'Hoạt động kinh doanh khác',
};
