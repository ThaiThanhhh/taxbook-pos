import 'dart:convert';

import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DailyProfit Unit Tests', () {
    test('fromJson đọc đúng tên trường snake_case của hợp đồng', () {
      final profit = DailyProfit.fromJson(const {
        'date': '2026-11-05',
        'revenue_vnd': 1500000,
        'expense_vnd': 900000,
        'profit_vnd': 600000,
      });
      expect(profit.profitVnd, 600000);
      expect(profit.isLoss, isFalse);
    });

    test('lãi âm được nhận diện là lỗ', () {
      final profit = DailyProfit.fromJson(const {
        'date': '2026-11-05',
        'revenue_vnd': 100000,
        'expense_vnd': 300000,
        'profit_vnd': -200000,
      });
      expect(profit.isLoss, isTrue);
    });

    test(
      'chặn số tiền vượt 9007199254740991, dạng 1e20, số lẻ và doanh thu âm',
      () {
        final atLimit = DailyProfit.fromJson(const {
          'date': '2026-11-05',
          'revenue_vnd': MoneyFormat.maxSafeVnd,
          'expense_vnd': 0,
          'profit_vnd': MoneyFormat.maxSafeVnd,
        });
        expect(atLimit.revenueVnd, MoneyFormat.maxSafeVnd);

        final scientific =
            jsonDecode(
                  '{"date":"2026-11-05","revenue_vnd":1e20,"expense_vnd":0,"profit_vnd":0}',
                )
                as Map<String, dynamic>;
        expect(() => DailyProfit.fromJson(scientific), throwsFormatException);

        expect(
          () => DailyProfit.fromJson(const {
            'date': '2026-11-05',
            'revenue_vnd': MoneyFormat.maxSafeVnd + 1,
            'expense_vnd': 0,
            'profit_vnd': 0,
          }),
          throwsFormatException,
        );

        expect(
          () => DailyProfit.fromJson(const {
            'date': '2026-11-05',
            'revenue_vnd': 12.5,
            'expense_vnd': 0,
            'profit_vnd': 12,
          }),
          throwsFormatException,
        );

        expect(
          () => DailyProfit.fromJson(const {
            'date': '2026-11-05',
            'revenue_vnd': -100,
            'expense_vnd': 0,
            'profit_vnd': -100,
          }),
          throwsFormatException,
        );
      },
    );
  });
}
