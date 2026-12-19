import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:flutter_test/flutter_test.dart';

/// ADR-012: đúng 5 nhóm ngành, không có "Khác"; dữ liệu cũ phải đọc được.
void main() {
  group('Industry · ADR-012', () {
    test('đúng 5 nhóm, mã chuẩn, theo thứ tự', () {
      expect(Industry.values.map((i) => i.code).toList(), [
        'GOODS_DISTRIBUTION',
        'SERVICE',
        'PRODUCTION_TRANSPORT',
        'RENTAL_AGENT',
        'DIGITAL_CONTENT',
      ]);
    });

    test('không còn nhóm OTHER / "Khác"', () {
      expect(Industry.values.any((i) => i.code == 'OTHER'), isFalse);
      expect(Industry.values.any((i) => i.label == 'Khác'), isFalse);
    });

    test('mã là duy nhất và nhãn là duy nhất', () {
      expect(Industry.values.map((i) => i.code).toSet().length, 5);
      expect(Industry.values.map((i) => i.label).toSet().length, 5);
    });

    test('tỷ lệ thuế đúng bảng ADR-012', () {
      expect(Industry.goodsDistribution.taxSummary, 'GTGT 1% · TNCN 0.5%');
      expect(Industry.service.taxSummary, 'GTGT 5% · TNCN 2%');
      expect(Industry.productionTransport.taxSummary, 'GTGT 3% · TNCN 1.5%');
      expect(Industry.rentalAgent.taxSummary, 'GTGT 5% · TNCN 5%');
      expect(Industry.digitalContent.taxSummary, 'GTGT 5% · TNCN 2%');
    });

    test('mặc định là GOODS_DISTRIBUTION', () {
      expect(Industry.defaultIndustry, Industry.goodsDistribution);
      expect(const BusinessSetupDraft().industry, Industry.goodsDistribution);
    });
  });

  group('Industry.parse', () {
    test('mã chuẩn → đúng nhóm (mọi nhóm round-trip)', () {
      for (final i in Industry.values) {
        expect(Industry.parse(i.code), i);
      }
    });

    test('mã cũ trước ADR-012 được chuyển sang nhóm mới', () {
      expect(Industry.parse('fb'), Industry.productionTransport);
      expect(Industry.parse('cafe'), Industry.productionTransport);
      expect(Industry.parse('other'), Industry.productionTransport);
      expect(Industry.parse('OTHER'), Industry.productionTransport);
      expect(Industry.parse('grocery'), Industry.goodsDistribution);
      expect(Industry.parse('fashion'), Industry.goodsDistribution);
      expect(Industry.parse('repair'), Industry.service);
    });

    test('null và chuỗi lạ → mặc định, không ném lỗi', () {
      expect(Industry.parse(null), Industry.defaultIndustry);
      expect(Industry.parse(''), Industry.defaultIndustry);
      expect(Industry.parse('khong_biet'), Industry.defaultIndustry);
    });
  });

  group('BusinessSetup · lưu/đọc', () {
    test('encode ghi mã chuẩn, decode đọc lại đúng', () {
      for (final i in Industry.values) {
        final s = BusinessSetup(
          shopName: 'Quán',
          phone: '0901234567',
          industry: i,
        );
        expect(s.encode().split('|').last, i.code);
        expect(BusinessSetup.decode(s.encode())?.industry, i);
      }
    });

    test('đọc bản đã lưu theo định dạng cũ (name enum) vẫn ra nhóm mới', () {
      expect(
        BusinessSetup.decode('Quán|Hà Nội|0901234567|fb')?.industry,
        Industry.productionTransport,
      );
      expect(
        BusinessSetup.decode('Quán||0901234567|repair')?.industry,
        Industry.service,
      );
    });
  });
}
