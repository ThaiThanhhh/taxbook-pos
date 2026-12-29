import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:flutter/foundation.dart';

@immutable
class SectorTaxRate {
  const SectorTaxRate({
    required this.vatRatePercent,
    required this.pitRevenueRatePercent,
  });

  factory SectorTaxRate.fromJson(Map<String, dynamic> json) {
    final vatValue = json['vat'] ?? json['vat_rate'];
    final pitValue = json['pit_revenue'] ?? json['pit_ratio'];
    if (vatValue is! num || pitValue is! num) {
      throw const FormatException('Tax sector is missing a configured VAT or PIT rate');
    }
    final rawVat = vatValue.toDouble();
    final rawPit = pitValue.toDouble();
    return SectorTaxRate(
      vatRatePercent: rawVat < 1 ? rawVat * 100 : rawVat,
      pitRevenueRatePercent: rawPit < 1 ? rawPit * 100 : rawPit,
    );
  }

  /// Thuế suất GTGT tính theo % (ví dụ: 1.0 = 1%).
  final double vatRatePercent;

  /// Thuế suất TNCN theo doanh thu tính theo % (ví dụ: 0.5 = 0.5%).
  final double pitRevenueRatePercent;

  /// Quy đổi sang phần vạn (basis points) để tính số nguyên chính xác.
  int get vatBps => (vatRatePercent * 100).round();
  int get pitBps => (pitRevenueRatePercent * 100).round();

  String get formattedVat => _formatPercent(vatRatePercent);
  String get formattedPit => _formatPercent(pitRevenueRatePercent);

  static String _formatPercent(double value) {
    if (value == value.roundToDouble()) {
      return '${value.toInt()}%';
    }
    return '$value%';
  }
}

@immutable
class TaxParams {
  const TaxParams({
    this.version = '2026.0-draft',
    this.status = 'DRAFT_UNVERIFIED',
    this.exemptThresholdVnd = 1000000000,
    this.method1MaxThresholdVnd = 3000000000,
    this.tier3ThresholdVnd = 50000000000,
    this.tier1ProfitRatePercent = 15,
    this.tier2ProfitRatePercent = 17,
    this.tier3ProfitRatePercent = 20,
    this.sectorRates = defaultSectorRates,
    this.isOfflineFallback = false,
  });

  factory TaxParams.fromJson(
    Map<String, dynamic> json, {
    bool isOfflineFallback = false,
  }) {
    final rawRates = json['industry_groups'] ?? json['rates'];
    final parsedRates = Map<TaxSector, SectorTaxRate>.from(defaultSectorRates);
    if (rawRates is Map<String, dynamic>) {
      for (final sector in TaxSector.values) {
        final sectorJson = rawRates[sector.name];
        if (sectorJson is Map<String, dynamic>) {
          parsedRates[sector] = SectorTaxRate.fromJson(sectorJson);
        }
      }
    }

    final profitRates = json['profit_rates'];
    double parseProfitRate(String key, double fallback) {
      if (profitRates is Map<String, dynamic> && profitRates[key] is num) {
        final value = (profitRates[key] as num).toDouble();
        return value < 1 ? value * 100 : value;
      }
      return fallback;
    }

    final exemptThreshold =
        (json['exempt_threshold_vnd'] as num?)?.toInt() ??
        (json['threshold_vnd'] as num?)?.toInt() ??
        1000000000;
    final method1MaxThreshold =
        (json['method1_max_threshold_vnd'] as num?)?.toInt() ??
        (json['tier2_threshold_vnd'] as num?)?.toInt() ??
        3000000000;
    final tier3Threshold =
        (json['tier3_threshold_vnd'] as num?)?.toInt() ?? 50000000000;

    return TaxParams(
      version: (json['version'] as String?) ?? '2026.0-draft',
      status: (json['status'] as String?) ?? 'DRAFT_UNVERIFIED',
      exemptThresholdVnd: exemptThreshold,
      method1MaxThresholdVnd: method1MaxThreshold,
      tier3ThresholdVnd: tier3Threshold,
      tier1ProfitRatePercent: parseProfitRate('tier1', 15),
      tier2ProfitRatePercent: parseProfitRate('tier2', 17),
      tier3ProfitRatePercent: parseProfitRate('tier3', 20),
      sectorRates: Map.unmodifiable(parsedRates),
      isOfflineFallback: isOfflineFallback,
    );
  }

  static const Map<TaxSector, SectorTaxRate> defaultSectorRates = {
    TaxSector.GOODS_DISTRIBUTION: SectorTaxRate(
      vatRatePercent: 1,
      pitRevenueRatePercent: 0.5,
    ),
    TaxSector.SERVICE: SectorTaxRate(
      vatRatePercent: 5,
      pitRevenueRatePercent: 2,
    ),
    TaxSector.PRODUCTION_TRANSPORT: SectorTaxRate(
      vatRatePercent: 3,
      pitRevenueRatePercent: 1.5,
    ),
    TaxSector.RENTAL_AGENT: SectorTaxRate(
      vatRatePercent: 5,
      pitRevenueRatePercent: 5,
    ),
    TaxSector.DIGITAL_CONTENT: SectorTaxRate(
      vatRatePercent: 5,
      pitRevenueRatePercent: 5,
    ),
    TaxSector.OTHER: SectorTaxRate(
      vatRatePercent: 2,
      pitRevenueRatePercent: 1,
    ),
  };

  static const TaxParams defaults = TaxParams();
  static const TaxParams offlineFallback = TaxParams(isOfflineFallback: true);

  final String version;
  final String status;
  final int exemptThresholdVnd;
  final int method1MaxThresholdVnd;
  final int tier3ThresholdVnd;
  final double tier1ProfitRatePercent;
  final double tier2ProfitRatePercent;
  final double tier3ProfitRatePercent;
  final Map<TaxSector, SectorTaxRate> sectorRates;
  final bool isOfflineFallback;

  bool get isDraftUnverified => status == 'DRAFT_UNVERIFIED';

  SectorTaxRate rateFor(TaxSector sector) =>
      sectorRates[sector] ?? defaultSectorRates[sector]!;

  TaxParams copyWith({
    String? version,
    String? status,
    int? exemptThresholdVnd,
    int? method1MaxThresholdVnd,
    int? tier3ThresholdVnd,
    double? tier1ProfitRatePercent,
    double? tier2ProfitRatePercent,
    double? tier3ProfitRatePercent,
    Map<TaxSector, SectorTaxRate>? sectorRates,
    bool? isOfflineFallback,
  }) {
    return TaxParams(
      version: version ?? this.version,
      status: status ?? this.status,
      exemptThresholdVnd: exemptThresholdVnd ?? this.exemptThresholdVnd,
      method1MaxThresholdVnd:
          method1MaxThresholdVnd ?? this.method1MaxThresholdVnd,
      tier3ThresholdVnd: tier3ThresholdVnd ?? this.tier3ThresholdVnd,
      tier1ProfitRatePercent:
          tier1ProfitRatePercent ?? this.tier1ProfitRatePercent,
      tier2ProfitRatePercent:
          tier2ProfitRatePercent ?? this.tier2ProfitRatePercent,
      tier3ProfitRatePercent:
          tier3ProfitRatePercent ?? this.tier3ProfitRatePercent,
      sectorRates: sectorRates ?? this.sectorRates,
      isOfflineFallback: isOfflineFallback ?? this.isOfflineFallback,
    );
  }
}
