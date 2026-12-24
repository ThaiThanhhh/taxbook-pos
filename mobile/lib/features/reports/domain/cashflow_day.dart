import 'package:flutter/foundation.dart';

/// Khớp schema CashflowDay trong api/openapi.yaml (`GET /reports/cashflow`).
/// Tiền là int VND. [netVnd] = [inflowVnd] - [outflowVnd] (có thể âm).
@immutable
class CashflowDay {
  const CashflowDay({
    required this.date,
    required this.inflowVnd,
    required this.outflowVnd,
  });

  factory CashflowDay.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    final inflow = json['inflow_vnd'];
    final outflow = json['outflow_vnd'];
    if (date is! String || date.isEmpty) {
      throw const FormatException('Trường "date" không hợp lệ.');
    }
    if (inflow is! num) {
      throw const FormatException('Trường "inflow_vnd" không phải số.');
    }
    if (outflow is! num) {
      throw const FormatException('Trường "outflow_vnd" không phải số.');
    }
    return CashflowDay(
      date: date,
      inflowVnd: inflow.toInt(),
      outflowVnd: outflow.toInt(),
    );
  }

  final String date;
  final int inflowVnd;
  final int outflowVnd;

  int get netVnd => inflowVnd - outflowVnd;

  bool get isNegative => netVnd < 0;

  DateTime? get parsedDate => DateTime.tryParse(date);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is CashflowDay &&
            other.date == date &&
            other.inflowVnd == inflowVnd &&
            other.outflowVnd == outflowVnd;
  }

  @override
  int get hashCode => Object.hash(date, inflowVnd, outflowVnd);
}
