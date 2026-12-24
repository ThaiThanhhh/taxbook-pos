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

    test('xác định đúng dòng tiền âm khi tiền ra lớn hơn tiền vào', () {
      final day = CashflowDay.fromJson(const {
        'date': '2026-12-21',
        'inflow_vnd': 300000,
        'outflow_vnd': 950000,
      });

      expect(day.netVnd, -650000);
      expect(day.isNegative, isTrue);
    });

    test('ném FormatException khi thiếu hoặc sai kiểu trường bắt buộc', () {
      expect(
        () => CashflowDay.fromJson(const {
          'date': '',
          'inflow_vnd': 1000,
          'outflow_vnd': 0,
        }),
        throwsFormatException,
      );
      expect(
        () => CashflowDay.fromJson(const {
          'date': '2026-12-20',
          'inflow_vnd': '1000',
          'outflow_vnd': 0,
        }),
        throwsFormatException,
      );
      expect(
        () => CashflowDay.fromJson(const {
          'date': '2026-12-20',
          'inflow_vnd': 1000,
        }),
        throwsFormatException,
      );
    });
  });
}
