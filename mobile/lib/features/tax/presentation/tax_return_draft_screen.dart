import 'dart:async';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/device_file_exporter.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/core/widgets/secondary_button.dart';
import 'package:dt13_pos/features/tax/data/prior_declaration_history_store.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/providers/tax_provider.dart';
import 'package:dt13_pos/features/tax/presentation/tax_screen.dart';
import 'package:dt13_pos/features/tax/presentation/widgets/prior_declaration_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

class TaxReturnDraftScreen extends ConsumerStatefulWidget {
  const TaxReturnDraftScreen({super.key});

  @override
  ConsumerState<TaxReturnDraftScreen> createState() =>
      _TaxReturnDraftScreenState();
}

class _TaxReturnDraftScreenState extends ConsumerState<TaxReturnDraftScreen> {
  String? _selectedPeriodId;
  SandboxPitMethod _selectedMethod = SandboxPitMethod.RATIO;

  TaxPeriodResult? _resolveSelected(List<TaxPeriodResult> periods) {
    if (periods.isEmpty) return null;
    if (_selectedPeriodId != null) {
      for (final item in periods) {
        if (item.id == _selectedPeriodId) return item;
      }
    }
    return _defaultPeriod(periods);
  }

  TaxPeriodResult _defaultPeriod(List<TaxPeriodResult> periods) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    // Ưu tiên kỳ quý hiện hành (hộ đến 50 tỷ khai theo quý) trước khi rơi về kỳ năm.
    final quarterlyCurrent = periods
        .where(
          (period) =>
              period.label.toUpperCase().contains('Q') &&
              period.startDate.compareTo(today) <= 0 &&
              period.endDate.compareTo(today) >= 0,
        )
        .toList(growable: false);
    if (quarterlyCurrent.isNotEmpty) return quarterlyCurrent.first;

    final anyCurrent = periods
        .where(
          (period) =>
              period.startDate.compareTo(today) <= 0 &&
              period.endDate.compareTo(today) >= 0,
        )
        .toList(growable: false);
    if (anyCurrent.isNotEmpty) {
      return anyCurrent.reduce(
        (latest, period) =>
            period.startDate.compareTo(latest.startDate) > 0 ? period : latest,
      );
    }

    return periods.reduce(
      (latest, period) =>
          period.endDate.compareTo(latest.endDate) > 0 ? period : latest,
    );
  }

  Future<void> _openImportPriorDeclaration(
    TaxPeriodResult? activePeriod,
  ) async {
    final result = await PriorDeclarationSheet.show(context);
    if (result == null || !mounted) return;
    ref.invalidate(remoteTaxPeriodsProvider);
    ref.invalidate(demoTaxCalculationProvider);
    if (activePeriod != null) {
      ref.invalidate(
        demoTaxCalculationByIdProvider((
          periodId: activePeriod.id,
          pitMethod: _selectedMethod,
        )),
      );
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Đã lưu kỳ thuế lịch sử ${result.periodLabel}.'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final periodsAsync = ref.watch(remoteTaxPeriodsProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: const AppBackButton(),
        titleSpacing: 4,
        titleTextStyle: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.onPrimary,
        ),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        title: const Text('Tờ khai & Chốt kỳ'),
      ),
      bottomNavigationBar: const AppBottomNavBar(selectedIndex: 1),
      body: periodsAsync.when(
        data: (items) {
          final selected = _resolveSelected(items);
          return _TaxPeriodContent(
            periods: items,
            period: selected,
            selectedMethod: _selectedMethod,
            onSelectPeriod: (periodId) =>
                setState(() => _selectedPeriodId = periodId),
            onSelectMethod: (method) =>
                setState(() => _selectedMethod = method),
            onImportPriorDeclaration: () =>
                unawaited(_openImportPriorDeclaration(selected)),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _NoTaxPeriod(
          message: error.toString(),
          onRetry: () => ref.invalidate(remoteTaxPeriodsProvider),
          onImportPriorDeclaration: () =>
              unawaited(_openImportPriorDeclaration(null)),
        ),
      ),
    );
  }
}

class _TaxPeriodContent extends ConsumerStatefulWidget {
  const _TaxPeriodContent({
    required this.periods,
    required this.period,
    required this.selectedMethod,
    required this.onSelectPeriod,
    required this.onSelectMethod,
    required this.onImportPriorDeclaration,
  });

  final List<TaxPeriodResult> periods;
  final TaxPeriodResult? period;
  final SandboxPitMethod selectedMethod;
  final ValueChanged<String> onSelectPeriod;
  final ValueChanged<SandboxPitMethod> onSelectMethod;
  final VoidCallback onImportPriorDeclaration;

  @override
  ConsumerState<_TaxPeriodContent> createState() => _TaxPeriodContentState();
}

class _TaxPeriodContentState extends ConsumerState<_TaxPeriodContent> {
  static const Uuid _uuid = Uuid();
  bool _isCheckingDraft = false;
  bool _isConfirming = false;
  final Map<String, String> _pendingConfirmKeys = {};

  Future<void> _exportDraftPdf() async {
    final period = widget.period;
    if (period == null || _isCheckingDraft) return;
    setState(() => _isCheckingDraft = true);
    try {
      final bytes = await ref
          .read(taxPeriodRepositoryProvider)
          .downloadReturnDraftPdf(
            period.id,
            pitMethod: period.isClosedForDemo ? null : widget.selectedMethod,
          );
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        _showMessage('Chưa có tờ khai nháp PDF cho kỳ này.');
        return;
      }
      final fileName = DeviceFileExporter.sanitizeFileName(
        'to_khai_${period.label}.pdf',
        fallback: 'to_khai_thue.pdf',
      );
      final saved = await ref
          .read(deviceFileExporterProvider)
          .saveAndOpen(
            bytes: bytes,
            fileName: fileName,
            mimeType: 'application/pdf',
          );
      if (!mounted) return;
      _showMessage('Đã lưu tờ khai PDF vào ${saved.location}.');
    } catch (error) {
      if (!mounted) return;
      _showMessage('Không thể xuất tờ khai PDF: $error');
    } finally {
      if (mounted) setState(() => _isCheckingDraft = false);
    }
  }

  Future<void> _confirmDemo(
    TaxPeriodResult period,
    TaxDemoCalculationResult? demoCalc, {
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
              ? 'Một số khoản chi phí thiếu chứng từ sẽ không được trừ thuế. '
                    'Bạn muốn tiếp tục chốt kỳ tạm tính? ($kTaxDemoDisclaimer)'
              : 'Sau khi chốt kỳ tạm tính ${period.label}, số liệu sẽ dùng làm kỳ đã kê khai cho các kỳ sau. '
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
        '${period.id}|${widget.selectedMethod.name}|$acceptExcludedExpenses';
    final confirmKey = _pendingConfirmKeys.putIfAbsent(
      keyFingerprint,
      _uuid.v4,
    );
    setState(() => _isConfirming = true);
    try {
      await ref
          .read(taxPeriodRepositoryProvider)
          .confirmDemoPeriod(
            periodId: period.id,
            pitMethod: widget.selectedMethod,
            sourceRevision: demoCalc?.sourceRevision,
            acceptExcludedExpenses: acceptExcludedExpenses,
            idempotencyKey: confirmKey,
          );
      _pendingConfirmKeys.remove(keyFingerprint);
      if (!mounted) return;
      ref.invalidate(remoteTaxPeriodsProvider);
      ref.invalidate(
        demoTaxCalculationByIdProvider((
          periodId: period.id,
          pitMethod: widget.selectedMethod,
        )),
      );
      _showMessage('Đã chốt kỳ tạm tính ${period.label}.');
    } on TaxPeriodRepositoryException catch (error) {
      if (!mounted) return;
      if (error.isExpenseReviewRequired && !acceptExcludedExpenses) {
        setState(() => _isConfirming = false);
        await _confirmDemo(period, demoCalc, acceptExcludedExpenses: true);
        return;
      }
      _showMessage(error.message);
    } catch (error) {
      if (!mounted) return;
      _showMessage('Không thể chốt kỳ tạm tính: $error');
    } finally {
      if (mounted) setState(() => _isConfirming = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final period = widget.period;
    if (period == null) {
      return _NoTaxPeriod(
        message:
            'Chưa có kỳ thuế nào. Bạn có thể nhập kỳ thuế đã kê khai trước đó hoặc thử lại sau.',
        onImportPriorDeclaration: widget.onImportPriorDeclaration,
      );
    }

    final demoCalcAsync = ref.watch(
      demoTaxCalculationByIdProvider((
        periodId: period.id,
        pitMethod: widget.selectedMethod,
      )),
    );
    final demoCalc = demoCalcAsync.value;
    final calc = demoCalc?.calculation;
    final review = demoCalc?.expenseReview;
    final priorHistory =
        ref.watch(priorDeclarationHistoryProvider).value ??
        const <SavedPriorDeclaration>[];

    final isClosed = period.isClosedForDemo;
    final isWholeYear =
        period.startDate.endsWith('-01-01') &&
        period.endDate.endsWith('-12-31');
    final String? confirmBlockedReason = calc?.annualPitSettlement == true
        ? 'Quyết toán TNCN năm là bản xuất nháp tổng hợp các kỳ đã chốt, không cần chốt lại.'
        : (calc?.bracketCode == 'B0' &&
                  !(calc?.vatThresholdCrossedBeforePeriod ?? false) &&
                  !isWholeYear
              ? 'Hộ doanh thu từ 1 tỷ trở xuống kê khai theo năm, không chốt lẻ từng quý.'
              : null);
    final statusColor = isClosed ? AppColors.success : AppColors.warning;
    final statusBackground = isClosed
        ? AppColors.successContainer
        : AppColors.warningContainer;
    final statusLabel = period.isLocked
        ? 'Đã chốt'
        : period.isDemoConfirmed
        ? 'Đã chốt tạm'
        : 'Bản nháp';

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.padding),
      children: [
        if (widget.periods.length > 1) ...[
          const Text(
            'Chọn kỳ thuế (lịch sử & hiện tại)',
            style: AppTypography.labelLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in widget.periods)
                ChoiceChip(
                  label: Text(
                    item.isClosedForDemo ? '${item.label} ✓' : item.label,
                  ),
                  selected: item.id == period.id,
                  onSelected: (_) => widget.onSelectPeriod(item.id),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.padding),
        ],
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.warningContainer,
            borderRadius: BorderRadius.circular(AppSpacing.radius),
            border: Border.all(
              color: AppColors.warning.withValues(alpha: 0.45),
            ),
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
        ),
        const SizedBox(height: AppSpacing.padding),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kỳ thuế · ${period.label} (${period.startDate} → ${period.endDate})',
                style: AppTypography.titleSmall,
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: statusBackground,
                  borderRadius: BorderRadius.circular(AppSpacing.radius),
                ),
                child: Text(
                  statusLabel,
                  style: AppTypography.labelLarge.copyWith(color: statusColor),
                ),
              ),
              if (period.confirmedAt != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Thời điểm chốt: ${period.confirmedAt}',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (!isClosed) ...[
          const SizedBox(height: 12),
          SegmentedButton<SandboxPitMethod>(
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
            selected: {widget.selectedMethod},
            showSelectedIcon: false,
            onSelectionChanged: (selection) =>
                widget.onSelectMethod(selection.first),
          ),
        ],
        const SizedBox(height: AppSpacing.padding),
        if (demoCalcAsync.isLoading)
          const AppCard(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(),
              ),
            ),
          )
        else if (demoCalcAsync.hasError)
          _buildCalcErrorCard(demoCalcAsync.error!, period)
        else
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Số liệu thuế kỳ này',
                  style: AppTypography.titleSmall,
                ),
                const SizedBox(height: 12),
                if ((calc?.revenueYtdVnd ?? period.ytdRevenueVnd) != null)
                  _SummaryLine(
                    label: 'Doanh thu lũy kế năm',
                    amount: calc?.revenueYtdVnd ?? period.ytdRevenueVnd,
                  )
                else if (period.revenueVnd != null)
                  _SummaryLine(
                    label: 'Doanh thu kỳ này',
                    amount: period.revenueVnd,
                  ),
                if (calc?.eligibleExpenseYtdVnd != null &&
                    calc!.eligibleExpenseYtdVnd! > 0)
                  _SummaryLine(
                    label: 'Chi phí hợp lệ lũy kế',
                    amount: calc.eligibleExpenseYtdVnd,
                  ),
                _SummaryLine(
                  label: 'GTGT phải nộp kỳ này',
                  amount: calc != null ? calc.vatDueVnd : period.vatVnd,
                ),
                _SummaryLine(
                  label: 'TNCN phải nộp kỳ này',
                  amount: calc != null ? calc.pitDueVnd : period.pitVnd,
                ),
                const Divider(height: 20),
                _SummaryLine(
                  label: 'Tổng thuế phải nộp',
                  amount: calc != null
                      ? calc.totalDueVnd
                      : period.totalTaxVndOrNull,
                  nullText: 'Chưa có dữ liệu',
                ),
                if (review != null && review.hasIssues) ...[
                  const SizedBox(height: 8),
                  Text(
                    review.needsInformationCount > 0
                        ? 'Cần rà soát ${review.needsInformationCount} khoản chi thiếu chứng từ '
                              '(${MoneyFormat.format(review.excludedExpenseTotalVnd)}).'
                        : 'Chưa ghi nhận chi phí hợp lệ trong kỳ.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Chỉ để tham khảo, không thay thế tư vấn thuế. $kTaxDemoDisclaimer',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.padding),
        SecondaryButton(
          label: 'Xuất tờ khai PDF',
          isLoading: _isCheckingDraft,
          onPressed: _isCheckingDraft ? null : _exportDraftPdf,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: widget.onImportPriorDeclaration,
          icon: const Icon(Icons.history_edu_outlined),
          label: const Text('Nhập kỳ thuế lịch sử'),
        ),
        if (!isClosed && confirmBlockedReason == null) ...[
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'Chốt kỳ tạm tính',
            isLoading: _isConfirming,
            onPressed: _isConfirming || demoCalcAsync.hasError
                ? null
                : () => unawaited(_confirmDemo(period, demoCalc)),
          ),
          const SizedBox(height: 8),
          Text(
            'Lưu ý: Thao tác này chỉ khóa số liệu tạm tính trên ứng dụng để tính tiếp các kỳ sau, không thay thế việc nộp tờ khai chính thức.',
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ] else if (!isClosed && confirmBlockedReason != null) ...[
          const SizedBox(height: 12),
          Text(
            confirmBlockedReason,
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
        if (priorHistory.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.padding),
          const Text(
            'Kỳ thuế lịch sử đã nhập',
            style: AppTypography.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final item in priorHistory) ...[
            _PriorDeclarationHistoryCard(item: item),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Widget _buildCalcErrorCard(Object error, TaxPeriodResult period) {
    final repoError = error is TaxPeriodRepositoryException ? error : null;
    final missingLabels = repoError?.missingPeriodLabels ?? const <String>[];
    TaxPeriodResult? missingPeriod;
    if (missingLabels.isNotEmpty) {
      final first = missingLabels.first.toUpperCase();
      for (final item in widget.periods) {
        if (item.label.toUpperCase() == first) {
          missingPeriod = item;
          break;
        }
      }
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Chưa tính được kỳ ${period.label}',
            style: AppTypography.titleSmall.copyWith(color: AppColors.error),
          ),
          const SizedBox(height: 8),
          Text(error.toString(), style: AppTypography.bodyMedium),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (missingPeriod != null)
                FilledButton(
                  onPressed: () => widget.onSelectPeriod(missingPeriod!.id),
                  child: Text('Chuyển sang kỳ ${missingPeriod.label}'),
                ),
              OutlinedButton.icon(
                onPressed: () => ref.invalidate(
                  demoTaxCalculationByIdProvider((
                    periodId: period.id,
                    pitMethod: widget.selectedMethod,
                  )),
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('Thử lại'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PriorDeclarationHistoryCard extends StatelessWidget {
  const _PriorDeclarationHistoryCard({required this.item});

  final SavedPriorDeclaration item;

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
                  '${item.periodLabel} (${item.startDate} → ${item.endDate})',
                  style: AppTypography.titleSmall,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.successContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Đã ghi nhận',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _SummaryLine(
            label: 'Doanh thu đã kê khai',
            amount: item.totalRevenueVnd,
          ),
          if (item.eligibleExpenseVnd > 0)
            _SummaryLine(
              label: 'Chi phí hợp lệ',
              amount: item.eligibleExpenseVnd,
            ),
          if (item.vatDeclaredVnd > 0)
            _SummaryLine(label: 'GTGT đã nộp', amount: item.vatDeclaredVnd),
          if (item.pitDeclaredVnd > 0)
            _SummaryLine(label: 'TNCN đã nộp', amount: item.pitDeclaredVnd),
          if (item.declarationReference != null &&
              item.declarationReference!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Mã tờ khai: ${item.declarationReference}',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.label,
    required this.amount,
    this.nullText = '—',
  });

  final String label;
  final int? amount;
  final String nullText;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: AppTypography.bodyMedium)),
          const SizedBox(width: 12),
          Text(
            amount == null ? nullText : MoneyFormat.format(amount!),
            style: amount == null
                ? AppTypography.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  )
                : AppTypography.money,
          ),
        ],
      ),
    );
  }
}

class _NoTaxPeriod extends StatelessWidget {
  const _NoTaxPeriod({
    required this.message,
    this.onRetry,
    this.onImportPriorDeclaration,
  });

  final String message;
  final VoidCallback? onRetry;
  final VoidCallback? onImportPriorDeclaration;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.padding),
        child: AppCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, color: AppColors.warning),
              const SizedBox(height: 8),
              const Text(
                'Chưa có dữ liệu kỳ thuế',
                style: AppTypography.titleSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: AppTypography.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              if (onRetry != null || onImportPriorDeclaration != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (onRetry != null)
                      OutlinedButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Thử lại'),
                      ),
                    if (onImportPriorDeclaration != null)
                      FilledButton.icon(
                        onPressed: onImportPriorDeclaration,
                        icon: const Icon(Icons.history_edu_outlined),
                        label: const Text('Nhập kỳ thuế lịch sử'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
