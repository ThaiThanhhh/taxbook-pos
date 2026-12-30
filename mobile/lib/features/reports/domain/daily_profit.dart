import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:flutter/foundation.dart';

/// Khớp schema DailyProfit trong api/openapi.yaml.
/// Tiền là int VND. [profitVnd] có thể âm (lỗ).
@immutable
class DailyProfit {
  const DailyProfit({
    required this.date,
    required this.revenueVnd,
    required this.expenseVnd,
    required this.profitVnd,
  });

  factory DailyProfit.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    if (date is! String || date.trim().isEmpty) {
      throw const FormatException('Trường "date" phải là chuỗi hợp lệ.');
    }
    return DailyProfit(
      date: date,
      revenueVnd: MoneyFormat.parseJsonInt(
        json['revenue_vnd'],
        field: 'revenue_vnd',
      ),
      expenseVnd: MoneyFormat.parseJsonInt(
        json['expense_vnd'],
        field: 'expense_vnd',
      ),
      profitVnd: MoneyFormat.parseJsonInt(
        json['profit_vnd'],
        field: 'profit_vnd',
        allowNegative: true,
      ),
    );
  }

  final String date;
  final int revenueVnd;
  final int expenseVnd;
  final int profitVnd;

  bool get isLoss => profitVnd < 0;
}
