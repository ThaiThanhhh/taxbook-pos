import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CashflowDay.fromJson', () {
    test('parse đúng schema OpenAPI và tính dòng tiền ròng dương', () {
      final day = CashflowDay.fromJson(const {
        'date': '2026-12-20',
        'inflow_vnd': 1500000,
        'outflow_vnd': 400000,
      });

      expect(day.date, '2026-12-20');
      expect(day.inflowVnd, 1500000);
      expect(day.outflowVnd, 400000);
      expect(day.netVnd, 1100000);
      expect(day.isNegative, isFalse);
      expect(day.parsedDate, DateTime(2026, 12, 20));
    });

    test('chấp nhận ngày 0/0 và số nguyên dạng double tròn (.0)', () {
      final zeroDay = CashflowDay.fromJson(const {
        'date': '2026-12-19',
        'inflow_vnd': 0,
        'outflow_vnd': 0,
      });
      expect(zeroDay.netVnd, 0);
      expect(zeroDay.isNegative, isFalse);

      final wholeDouble = CashflowDay.fromJson(const {
        'date': '2026-12-20',
        'inflow_vnd': 1000.0,
        'outflow_vnd': 200.0,
      });
      expect(wholeDouble.inflowVnd, 1000);
      expect(wholeDouble.outflowVnd, 200);
      expect(wholeDouble.netVnd, 800);
    });

    test('xác định đúng dòng tiền âm khi tiền ra lớn hơn tiền vào', () {
      final day = CashflowDay.fromJson(const {
        'date': '2026-12-21',
        'inflow_vnd': 300000,
        'outflow_vnd': 950000,
      });

      expect(day.netVnd, -650000);
      expect(day.isNegative, isTrue);
    });

    test(
      'ném FormatException khi date sai định dạng hoặc không tồn tại trên lịch',
      () {
        for (final badDate in [
          null,
          '',
          'abc',
          '20-12-2026',
          '2026-12-20T00:00:00Z',
          '2026-02-30',
          '2026-13-01',
          '2025-02-29',
        ]) {
          expect(
            () => CashflowDay.fromJson({
              'date': badDate,
              'inflow_vnd': 1000,
              'outflow_vnd': 200,
            }),
            throwsFormatException,
            reason: 'Phải từ chối date=$badDate',
          );
        }
      },
    );

    test(
      'ném FormatException khi inflow_vnd hoặc outflow_vnd âm, lẻ thập phân hoặc sai kiểu',
      () {
        for (final badAmount in [
          null,
          '1000',
          true,
          -1,
          -200.0,
          1000.5,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]) {
          expect(
            () => CashflowDay.fromJson({
              'date': '2026-12-20',
              'inflow_vnd': badAmount,
              'outflow_vnd': 0,
            }),
            throwsFormatException,
            reason: 'Phải từ chối inflow_vnd=$badAmount',
          );
          expect(
            () => CashflowDay.fromJson({
              'date': '2026-12-20',
              'inflow_vnd': 0,
              'outflow_vnd': badAmount,
            }),
            throwsFormatException,
            reason: 'Phải từ chối outflow_vnd=$badAmount',
          );
        }
      },
    );
  });
}
