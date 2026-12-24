import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/core/widgets/secondary_button.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

class TaxReturnDraftScreen extends ConsumerWidget {
  const TaxReturnDraftScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final periods = ref.watch(remoteTaxPeriodsProvider);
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
      body: periods.when(
        data: (items) => _TaxPeriodContent(period: _currentPeriod(items)),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _NoTaxPeriod(message: error.toString()),
      ),
    );
  }

  TaxPeriodResult? _currentPeriod(List<TaxPeriodResult> periods) {
    if (periods.isEmpty) return null;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final currentPeriods = periods
        .where(
          (period) =>
              period.startDate.compareTo(today) <= 0 &&
              period.endDate.compareTo(today) >= 0,
        )
        .toList(growable: false);
    if (currentPeriods.isNotEmpty) {
      return currentPeriods.reduce(
        (latest, period) =>
            period.startDate.compareTo(latest.startDate) > 0 ? period : latest,
      );
    }
    return periods.reduce(
      (latest, period) =>
          period.endDate.compareTo(latest.endDate) > 0 ? period : latest,
    );
  }
}

class _TaxPeriodContent extends ConsumerStatefulWidget {
  const _TaxPeriodContent({required this.period});

  final TaxPeriodResult? period;

  @override
  ConsumerState<_TaxPeriodContent> createState() => _TaxPeriodContentState();
}

class _TaxPeriodContentState extends ConsumerState<_TaxPeriodContent> {
  static const Uuid _uuid = Uuid();
  bool _isCheckingDraft = false;
  bool _isConfirming = false;
  String? _confirmKeyPeriodId;
  String? _confirmIdempotencyKey;

  Future<void> _checkDraft() async {
    final period = widget.period;
    if (period == null || _isCheckingDraft) return;
    setState(() => _isCheckingDraft = true);
    try {
      final available = await ref
          .read(taxPeriodRepositoryProvider)
          .checkReturnDraftAvailable(period.id);
      if (!mounted) return;
      _showMessage(
        available
            ? 'Tờ khai nháp đã sẵn sàng trên máy chủ.'
            : 'Chưa thể tải tờ khai nháp; có thể đang ngoại tuyến hoặc chưa có tệp.',
      );
    } catch (error) {
      if (!mounted) return;
      _showMessage('Không thể kiểm tra tờ khai nháp: $error');
    } finally {
      if (mounted) setState(() => _isCheckingDraft = false);
    }
  }

  Future<void> _confirmPeriod() async {
    final period = widget.period;
    if (period == null || period.isLocked || _isConfirming) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Chốt kỳ thuế'),
        content: const Text(
          'Sau khi chốt không sửa được số liệu kỳ này. Bạn chắc chắn muốn chốt kỳ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Chốt kỳ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    if (_confirmKeyPeriodId != period.id || _confirmIdempotencyKey == null) {
      _confirmKeyPeriodId = period.id;
      _confirmIdempotencyKey = _uuid.v4();
    }
    setState(() => _isConfirming = true);
    try {
      await ref
          .read(taxPeriodRepositoryProvider)
          .confirmPeriod(period.id, idempotencyKey: _confirmIdempotencyKey);
      _confirmIdempotencyKey = null;
      _confirmKeyPeriodId = null;
      if (!mounted) return;
      ref.invalidate(remoteTaxPeriodsProvider);
      _showMessage('Đã chốt kỳ thuế ${period.label}.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(error.toString());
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
    final AsyncValue<LedgerPage>? expenseAsync;
    if (period == null) {
      expenseAsync = null;
    } else {
      final from = DateTime.parse(period.startDate);
      final to = DateTime.parse(period.endDate);
      expenseAsync = ref.watch(
        ledgerPageProvider(from: from, to: to, book: 'EXPENSE'),
      );
    }
    final expensePage = expenseAsync?.value;
    final expenseTotal =
        expensePage?.items.fold<int>(
          0,
          (total, entry) => total + entry.amountVnd.abs(),
        ) ??
        0;
    final expenseHasMore = expensePage?.hasMore ?? false;
    final expenseHasError = expenseAsync?.hasError ?? false;

    if (period == null) {
      return const _NoTaxPeriod(
        message:
            'Chưa có kỳ thuế trên máy chủ. Khi ngoại tuyến, chưa thể chốt kỳ hoặc tải tờ khai.',
      );
    }

    final statusColor = period.status == 'CONFIRMED'
        ? AppColors.success
        : AppColors.warning;
    final statusBackground = period.status == 'CONFIRMED'
        ? AppColors.successContainer
        : AppColors.warningContainer;
    final statusLabel = switch (period.status) {
      'CONFIRMED' => 'Đã chốt',
      'DRAFT' => 'Bản nháp',
      _ => period.status,
    };

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.padding),
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kỳ thuế hiện tại · ${period.label}',
                style: AppTypography.titleSmall,
              ),
              const SizedBox(height: 12),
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
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.padding),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Số liệu thuế tạm tính',
                style: AppTypography.titleSmall,
              ),
              const SizedBox(height: 12),
              _SummaryLine(label: 'Doanh thu', amount: period.revenueVnd ?? 0),
              _SummaryLine(
                label: 'Chi phí',
                amount: expenseTotal,
                detail: expenseHasMore
                    ? 'Ít nhất ${MoneyFormat.format(expenseTotal)}'
                    : expenseHasError
                    ? 'Chưa đồng bộ được dữ liệu chi phí'
                    : null,
              ),
              _SummaryLine(label: 'GTGT', amount: period.vatVnd ?? 0),
              _SummaryLine(label: 'TNCN', amount: period.pitVnd ?? 0),
              const SizedBox(height: 8),
              Text(
                'Chỉ để tham khảo, không thay thế tư vấn thuế.',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              if (expenseHasError) ...[
                const SizedBox(height: 8),
                Text(
                  'Dữ liệu chi phí đang ngoại tuyến; số tiền trên chỉ là phần đã tải.',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.warning,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.padding),
        SecondaryButton(
          label: 'Tải tờ khai nháp (PDF/XLSX)',
          isLoading: _isCheckingDraft,
          onPressed: _isCheckingDraft ? null : _checkDraft,
        ),
        if (period.status == 'DRAFT') ...[
          const SizedBox(height: 12),
          PrimaryButton(
            label: 'Chốt kỳ thuế',
            isLoading: _isConfirming,
            onPressed: _isConfirming ? null : _confirmPeriod,
          ),
        ],
      ],
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.label, required this.amount, this.detail});

  final String label;
  final int amount;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final detailText = detail;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: AppTypography.bodyMedium)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(MoneyFormat.format(amount), style: AppTypography.money),
              if (detailText != null)
                Text(
                  detailText,
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.warning,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NoTaxPeriod extends StatelessWidget {
  const _NoTaxPeriod({required this.message});

  final String message;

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
            ],
          ),
        ),
      ),
    );
  }
}
