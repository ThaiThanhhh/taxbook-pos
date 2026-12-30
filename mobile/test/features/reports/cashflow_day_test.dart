import 'dart:convert';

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

    test(
      'chấp nhận giá trị sát biên và đúng biên an toàn 9007199254740991',
      () {
        final maxIntDay = CashflowDay.fromJson(const {
          'date': '2026-12-20',
          'inflow_vnd': CashflowDay.maxSafeMoneyVnd,
          'outflow_vnd': 0,
        });
        expect(maxIntDay.inflowVnd, 9007199254740991);
        expect(maxIntDay.outflowVnd, 0);

        final maxDoubleDay = CashflowDay.fromJson(const {
          'date': '2026-12-20',
          'inflow_vnd': 9007199254740991.0,
          'outflow_vnd': 0.0,
        });
        expect(maxDoubleDay.inflowVnd, 9007199254740991);
        expect(maxDoubleDay.outflowVnd, 0);

        final nearMaxDay = CashflowDay.fromJson(const {
          'date': '2026-12-20',
          'inflow_vnd': 9007199254740990,
          'outflow_vnd': 1e6,
        });
        expect(nearMaxDay.inflowVnd, 9007199254740990);
        expect(nearMaxDay.outflowVnd, 1000000);
      },
    );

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
          9007199254740992,
          9007199254740992.0,
          9223372036854775807,
          1e16,
          1e20,
          1e308,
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

    test(
      'ném FormatException khi parse JSON dạng số mũ vượt giới hạn an toàn như 1e20',
      () {
        final overflowInflow =
            jsonDecode(
                  '{"date":"2026-12-20","inflow_vnd":1e20,"outflow_vnd":0}',
                )
                as Map<String, dynamic>;
        final overflowOutflow =
            jsonDecode(
                  '{"date":"2026-12-20","inflow_vnd":0,"outflow_vnd":1e20}',
                )
                as Map<String, dynamic>;

        expect(
          () => CashflowDay.fromJson(overflowInflow),
          throwsFormatException,
        );
        expect(
          () => CashflowDay.fromJson(overflowOutflow),
          throwsFormatException,
        );
      },
    );

    test(
      'parse đủ 6 trường mở rộng cash/bank/other và chặn giá trị vượt biên an toàn',
      () {
        final day = CashflowDay.fromJson(const {
          'date': '2026-12-20',
          'inflow_vnd': 1500000,
          'outflow_vnd': 400000,
          'cash_inflow_vnd': 900000,
          'cash_outflow_vnd': 250000,
          'bank_inflow_vnd': 500000,
          'bank_outflow_vnd': 150000,
          'other_inflow_vnd': 100000,
          'other_outflow_vnd': 0,
        });

        expect(day.cashInflowVnd, 900000);
        expect(day.cashOutflowVnd, 250000);
        expect(day.cashNetVnd, 650000);
        expect(day.bankInflowVnd, 500000);
        expect(day.bankOutflowVnd, 150000);
        expect(day.bankNetVnd, 350000);
        expect(day.otherInflowVnd, 100000);
        expect(day.otherOutflowVnd, 0);
        expect(day.otherNetVnd, 100000);
        expect(day.hasChannelBreakdown, isTrue);

        for (final field in const [
          'cash_inflow_vnd',
          'cash_outflow_vnd',
          'bank_inflow_vnd',
          'bank_outflow_vnd',
          'other_inflow_vnd',
          'other_outflow_vnd',
        ]) {
          for (final bad in [-1, 100.5, 9007199254740992, 1e20, '500']) {
            expect(
              () => CashflowDay.fromJson({
                'date': '2026-12-20',
                'inflow_vnd': 1000,
                'outflow_vnd': 0,
                field: bad,
              }),
              throwsFormatException,
              reason: 'Phải chặn $field=$bad',
            );
          }
        }
      },
    );
  });
}
