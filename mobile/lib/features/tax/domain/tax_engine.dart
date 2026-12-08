// ignore_for_file: constant_identifier_names

import 'package:dt13_pos/features/tax/domain/tax_params.dart';

enum TaxSector {
  GOODS_DISTRIBUTION,
  SERVICE,
  PRODUCTION_TRANSPORT,
  RENTAL_AGENT,
  DIGITAL_CONTENT;

  static TaxSector? tryFromCode(String? code) {
    if (code == null) return null;
    for (final sector in TaxSector.values) {
      if (sector.name == code) return sector;
    }
    // Tương thích dữ liệu cũ trước khi bỏ OTHER (ADR-012)
    if (code == 'OTHER') {
      return TaxSector.PRODUCTION_TRANSPORT;
    }
    return null;
  }
}

class TaxCalculation {
  const TaxCalculation({
    required this.annualRevenue,
    required this.totalExpense,
    required this.gtgt,
    required this.tncnCach1,
    required this.tncnLoiNhuan,
  });

  final int annualRevenue;
  final int totalExpense;
  final int gtgt;
  final int? tncnCach1;
  final int tncnLoiNhuan;

  int? get totalTaxCach1 => tncnCach1 == null ? null : gtgt + tncnCach1!;
  int get totalTaxLoiNhuan => gtgt + tncnLoiNhuan;
  bool get isExempt => gtgt == 0 && (tncnCach1 ?? 0) == 0 && tncnLoiNhuan == 0;
}

class TaxEngine {
  const TaxEngine({this.params = TaxParams.defaults});

  final TaxParams params;

  TaxCalculation calculateTax({
    required TaxSector sector,
    required int annualRevenue,
    required int totalExpense,
    TaxParams? overrideParams,
  }) {
    final effectiveParams = overrideParams ?? params;

    // ADR-018: Cận trên thuộc khung dưới (<= ngưỡng miễn thuế thì được miễn 0đ)
    if (annualRevenue <= effectiveParams.exemptThresholdVnd) {
      return TaxCalculation(
        annualRevenue: annualRevenue,
        totalExpense: totalExpense,
        gtgt: 0,
        tncnCach1: 0,
        tncnLoiNhuan: 0,
      );
    }

    final sectorRate = effectiveParams.rateFor(sector);

    // ADR-018: Mốc biên cận trên thuộc khung dưới
    final profitRatePercent =
        annualRevenue <= effectiveParams.method1MaxThresholdVnd
        ? effectiveParams.tier1ProfitRatePercent
        : annualRevenue <= effectiveParams.tier3ThresholdVnd
        ? effectiveParams.tier2ProfitRatePercent
        : effectiveParams.tier3ProfitRatePercent;
    final profitRateBps = (profitRatePercent * 100).round();

    final taxableProfit = annualRevenue > totalExpense
        ? annualRevenue - totalExpense
        : 0;
    final overExemptRevenue =
        annualRevenue - effectiveParams.exemptThresholdVnd;

    return TaxCalculation(
      annualRevenue: annualRevenue,
      totalExpense: totalExpense,
      gtgt: annualRevenue * sectorRate.vatBps ~/ 10000,
      tncnCach1: annualRevenue <= effectiveParams.method1MaxThresholdVnd
          ? (overExemptRevenue * sectorRate.pitBps ~/ 10000)
          : null,
      tncnLoiNhuan: taxableProfit * profitRateBps ~/ 10000,
    );
  }
}
