import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/tax/data/tax_params_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    });

TaxSector _sectorForCategory(String? category, TaxSector fallbackSector) {
  return TaxSector.tryFromCode(category) ?? fallbackSector;
}
