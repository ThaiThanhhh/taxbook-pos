import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:dt13_pos/features/tax/domain/tax_params.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = TaxEngine();
  final testCases = [
    (
      id: 'TC-TAX-001',
      sector: TaxSector.GOODS_DISTRIBUTION,
      revenue: 2400000000,
      expense: 2200000000,
      gtgt: 24000000,
      tncnCach1: 7000000,
      tncnLoiNhuan: 30000000,
    ),
    (
      id: 'TC-TAX-002',
      sector: TaxSector.PRODUCTION_TRANSPORT,
      revenue: 1800000000,
      expense: 1500000000,
      gtgt: 54000000,
      tncnCach1: 12000000,
      tncnLoiNhuan: 45000000,
    ),
    (
      id: 'TC-TAX-003',
      sector: TaxSector.SERVICE,
      revenue: 1200000000,
      expense: 900000000,
      gtgt: 60000000,
      tncnCach1: 4000000,
      tncnLoiNhuan: 45000000,
    ),
    (
      id: 'TC-TAX-004 (Biên 1 tỷ thuộc khung miễn thuế - ADR-018)',
      sector: TaxSector.SERVICE,
      revenue: 1000000000,
      expense: 0,
      gtgt: 0,
      tncnCach1: 0,
      tncnLoiNhuan: 0,
    ),
    (
      id: 'TC-TAX-005 (Vượt ngưỡng 1 tỷ 1 đồng)',
      sector: TaxSector.SERVICE,
      revenue: 1000000001,
      expense: 900000000,
      gtgt: 50000000,
      tncnCach1: 0,
      tncnLoiNhuan: 15000000,
    ),
    (
      id: 'TC-TAX-006 (Khung > 3–50 tỷ)',
      sector: TaxSector.GOODS_DISTRIBUTION,
      revenue: 4000000000,
      expense: 3500000000,
      gtgt: 40000000,
      tncnCach1: null,
      tncnLoiNhuan: 85000000,
    ),
    (
      id: 'TC-TAX-007 (Cho thuê tài sản / đại lý - ADR-012)',
      sector: TaxSector.RENTAL_AGENT,
      revenue: 2000000000,
      expense: 1000000000,
      gtgt: 100000000,
      tncnCach1: 50000000,
      tncnLoiNhuan: 150000000,
    ),
    (
      id: 'TC-TAX-008 (Nội dung thông tin số - ADR-012)',
      sector: TaxSector.DIGITAL_CONTENT,
      revenue: 2000000000,
      expense: 1200000000,
      gtgt: 100000000,
      tncnCach1: 50000000,
      tncnLoiNhuan: 120000000,
    ),
    (
      id: 'TC-TAX-009 (Biên 3 tỷ thuộc khung dưới 15% - ADR-018)',
      sector: TaxSector.GOODS_DISTRIBUTION,
      revenue: 3000000000,
      expense: 2000000000,
      gtgt: 30000000,
      tncnCach1: 10000000,
      tncnLoiNhuan: 150000000,
    ),
    (
      id: 'TC-TAX-012 (Vượt biên 3 tỷ 1 đồng chuyển bậc 17% - ADR-018)',
      sector: TaxSector.GOODS_DISTRIBUTION,
      revenue: 3000000001,
      expense: 2000000000,
      gtgt: 30000000,
      tncnCach1: null,
      tncnLoiNhuan: 170000000,
    ),
    (
      id: 'TC-TAX-010 (Biên 50 tỷ thuộc khung dưới 17% - ADR-018)',
      sector: TaxSector.GOODS_DISTRIBUTION,
      revenue: 50000000000,
      expense: 40000000000,
      gtgt: 500000000,
      tncnCach1: null,
      tncnLoiNhuan: 1700000000,
    ),
    (
      id: 'TC-TAX-011 (Vượt biên 50 tỷ áp dụng bậc 20% - ADR-018)',
      sector: TaxSector.GOODS_DISTRIBUTION,
      revenue: 50000000001,
      expense: 40000000000,
      gtgt: 500000000,
      tncnCach1: null,
      tncnLoiNhuan: 2000000000,
    ),
  ];

  for (final testCase in testCases) {
    test(testCase.id, () {
      final result = engine.calculateTax(
        sector: testCase.sector,
        annualRevenue: testCase.revenue,
        totalExpense: testCase.expense,
      );

      expect(result.gtgt, testCase.gtgt);
      expect(result.tncnCach1, testCase.tncnCach1);
      expect(result.tncnLoiNhuan, testCase.tncnLoiNhuan);
    });
  }

  test(
    'recalculates dynamically when TaxParams thresholds change (ADR-013)',
    () {
      final raisedThresholdParams = TaxParams.defaults.copyWith(
        exemptThresholdVnd: 1500000000,
      );
      final customEngine = TaxEngine(params: raisedThresholdParams);

      final result = customEngine.calculateTax(
        sector: TaxSector.SERVICE,
        annualRevenue: 1400000000,
        totalExpense: 900000000,
      );

      expect(result.gtgt, 0);
      expect(result.tncnCach1, 0);
      expect(result.tncnLoiNhuan, 0);
    },
  );

  test('BA v2 industry mapping recognizes OTHER without remapping it', () {
    expect(TaxSector.tryFromCode('OTHER'), TaxSector.OTHER);
    final parsed = TaxParams.fromJson({
      'schema_version': 2,
      'version': '2026.2-draft',
      'status': 'DRAFT_UNVERIFIED',
      'industry_groups': {
        for (final sector in TaxSector.values)
          sector.name: {
            'vat_rate': sector == TaxSector.OTHER ? 0.02 : 0.05,
            'pit_ratio': sector == TaxSector.OTHER ? 0.01 : 0.05,
          },
      },
    });
    expect(parsed.rateFor(TaxSector.OTHER).vatRatePercent, 2);
    expect(parsed.rateFor(TaxSector.OTHER).pitRevenueRatePercent, 1);
    expect(parsed.isDraftUnverified, isTrue);
  });

  test(
    'TaxParams.fromJson đọc đúng schema 2026.3-draft (annual_exemption_threshold_vnd & brackets)',
    () {
      final parsed = TaxParams.fromJson(const {
        'schema_version': 2,
        'version': '2026.3-draft',
        'status': 'DRAFT_UNVERIFIED',
        'annual_exemption_threshold_vnd': 1200000000,
        'brackets': [
          {'code': 'B0', 'revenue_max_vnd': 1200000000},
          {
            'code': 'B1',
            'revenue_max_vnd': 3500000000,
            'pit_formula': {'method': 'CHOICE', 'profit_rate': 0.16},
          },
          {
            'code': 'B2',
            'revenue_max_vnd': 55000000000,
            'pit_formula': {'method': 'PROFIT_TIMES_RATE', 'rate': 0.18},
          },
          {
            'code': 'B3',
            'revenue_max_vnd': null,
            'pit_formula': {'method': 'PROFIT_TIMES_RATE', 'rate': 0.22},
          },
        ],
        'sectors': [
          {'code': 'GOODS_DISTRIBUTION', 'vat_rate': 0.01, 'pit_rate': 0.005},
          {'code': 'DIGITAL_CONTENT', 'vat_rate': 0.05, 'pit_rate': 0.05},
        ],
      });

      expect(parsed.version, '2026.3-draft');
      expect(parsed.exemptThresholdVnd, 1200000000);
      expect(parsed.method1MaxThresholdVnd, 3500000000);
      expect(parsed.tier3ThresholdVnd, 55000000000);
      expect(parsed.tier1ProfitRatePercent, 16);
      expect(parsed.tier2ProfitRatePercent, 18);
      expect(parsed.tier3ProfitRatePercent, 22);
      expect(
        parsed.rateFor(TaxSector.DIGITAL_CONTENT).pitRevenueRatePercent,
        5,
      );
    },
  );
}
