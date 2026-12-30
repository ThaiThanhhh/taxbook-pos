import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/tax/data/tax_params_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Duration? _noRetry(int retryCount, Object error) => null;

final taxProvider =
    FutureProvider.family<
      TaxCalculation,
      ({TaxSector sector, DateTime from, DateTime to})
    >((ref, query) async {
      final paramsFuture = ref.watch(taxParamsProvider.future);
      final revenuePageFuture = ref.watch(
        ledgerPageProvider(
          from: query.from,
          to: query.to,
          book: 'REVENUE',
        ).future,
      );
      final expensePageFuture = ref.watch(
        ledgerPageProvider(
          from: query.from,
          to: query.to,
          book: 'EXPENSE',
        ).future,
      );

      final params = await paramsFuture;
      final pages = await Future.wait([revenuePageFuture, expensePageFuture]);
      final revenuePage = pages[0];
      final expensePage = pages[1];

      if (revenuePage.hasMore || expensePage.hasMore) {
        throw StateError(
          'Chưa thể tính thuế vì dữ liệu sổ doanh thu hoặc chi phí còn trang chưa tải.',
        );
      }

      final profile = ref.watch(businessProfileNotifierProvider).value;
      final fallbackSector =
          profile?.primarySector ?? TaxSector.GOODS_DISTRIBUTION;

      final annualRevenue = revenuePage.items
          .where(
            (entry) =>
                _sectorForCategory(entry.category, fallbackSector) ==
                query.sector,
          )
          .fold<int>(0, (total, entry) => total + entry.signedAmount);
      final totalExpense = expensePage.items
          .where(
            (entry) =>
                _sectorForCategory(entry.category, fallbackSector) ==
                query.sector,
          )
          .fold<int>(0, (total, entry) => total + entry.amountVnd.abs());

      return TaxEngine(params: params).calculateTax(
        sector: query.sector,
        annualRevenue: annualRevenue,
        totalExpense: totalExpense,
      );
    }, retry: _noRetry);

final remoteTaxPeriodProvider =
    FutureProvider.family<TaxPeriodResult?, ({DateTime from, DateTime to})>((
      ref,
      query,
    ) async {
      final periods = await ref.watch(remoteTaxPeriodsProvider.future);
      final startDate = _isoDate(query.from);
      final endDate = _isoDate(query.to);
      for (final period in periods) {
        if (period.startDate == startDate && period.endDate == endDate) {
          return period;
        }
      }
      return null;
    }, retry: _noRetry);

/// Tính thuế từ backend sandbox (`POST /tax/demo/periods/{id}/calculate`)
/// theo kỳ đã chọn và phương pháp `RATIO` hoặc `INCOME`.
/// Nếu kỳ đã chốt (`DEMO_CONFIRMED` hoặc `CONFIRMED`), trả về số liệu đã chốt
/// từ `GET /tax/periods` mà không gọi lại `/calculate` (tránh `409 PERIOD_LOCKED`).
final demoTaxCalculationProvider =
    FutureProvider.family<
      TaxDemoCalculationResult?,
      ({DateTime from, DateTime to, SandboxPitMethod pitMethod})
    >((ref, query) async {
      final matchedPeriod = await ref.watch(
        remoteTaxPeriodProvider((from: query.from, to: query.to)).future,
      );
      if (matchedPeriod == null) return null;
      if (matchedPeriod.isClosedForDemo) {
        return TaxDemoCalculationResult.fromConfirmedPeriod(matchedPeriod);
      }
      return ref
          .watch(taxPeriodRepositoryProvider)
          .calculateDemoPeriod(
            periodId: matchedPeriod.id,
            pitMethod: query.pitMethod,
          );
    }, retry: _noRetry);

/// Tính thuế sandbox trực tiếp theo `periodId` (dùng trên M-72 khi chọn kỳ lịch sử).
final demoTaxCalculationByIdProvider =
    FutureProvider.family<
      TaxDemoCalculationResult,
      ({String periodId, SandboxPitMethod pitMethod})
    >((ref, query) async {
      final periods = await ref.watch(remoteTaxPeriodsProvider.future);
      for (final period in periods) {
        if (period.id == query.periodId && period.isClosedForDemo) {
          return TaxDemoCalculationResult.fromConfirmedPeriod(period);
        }
      }
      return ref
          .watch(taxPeriodRepositoryProvider)
          .calculateDemoPeriod(
            periodId: query.periodId,
            pitMethod: query.pitMethod,
          );
    }, retry: _noRetry);

String _isoDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

TaxSector _sectorForCategory(String? category, TaxSector fallbackSector) {
  return TaxSector.tryFromCode(category) ?? fallbackSector;
}
