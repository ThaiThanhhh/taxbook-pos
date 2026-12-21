import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/tax/data/tax_params_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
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

final remoteTaxPeriodCalculationProvider =
    FutureProvider.family<
      TaxPeriodResult?,
      ({DateTime from, DateTime to, PitMethodApi? pitMethod})
    >((ref, query) async {
      final periods = await ref.watch(remoteTaxPeriodsProvider.future);
      final startDate = query.from.toIso8601String().split('T').first;
      final endDate = query.to.toIso8601String().split('T').first;
      TaxPeriodResult? matchedPeriod;
      for (final period in periods) {
        if (period.startDate == startDate && period.endDate == endDate) {
          matchedPeriod = period;
          break;
        }
      }
      if (matchedPeriod == null || matchedPeriod.isLocked) return matchedPeriod;

      try {
        return await ref
            .read(taxPeriodRepositoryProvider)
            .calculateTaxPeriod(
              periodId: matchedPeriod.id,
              pitMethod: query.pitMethod,
            );
      } on TimeoutException {
        final hasCalculatedData =
            matchedPeriod.revenueVnd != null ||
            matchedPeriod.vatVnd != null ||
            matchedPeriod.pitVnd != null;
        return hasCalculatedData ? matchedPeriod : null;
      } on DioException {
        final hasCalculatedData =
            matchedPeriod.revenueVnd != null ||
            matchedPeriod.vatVnd != null ||
            matchedPeriod.pitVnd != null;
        return hasCalculatedData ? matchedPeriod : null;
      }
    });

TaxSector _sectorForCategory(String? category, TaxSector fallbackSector) {
  return TaxSector.tryFromCode(category) ?? fallbackSector;
}
