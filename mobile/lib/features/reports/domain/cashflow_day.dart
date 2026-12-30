import 'package:flutter/foundation.dart';

/// Khớp schema CashflowDay trong api/openapi.yaml (`GET /reports/cashflow`).
/// Tiền là số nguyên không âm (VND). [netVnd] = [inflowVnd] - [outflowVnd] (có thể âm).
@immutable
class CashflowDay {
  const CashflowDay({
    required this.date,
    required this.inflowVnd,
    required this.outflowVnd,
    this.cashInflowVnd = 0,
    this.cashOutflowVnd = 0,
    this.bankInflowVnd = 0,
    this.bankOutflowVnd = 0,
    this.otherInflowVnd = 0,
    this.otherOutflowVnd = 0,
  });

  factory CashflowDay.fromJson(Map<String, dynamic> json) {
    final validDate = _parseValidIsoDate(json['date']);
    final inflow = _parseNonNegativeMoney(json['inflow_vnd'], 'inflow_vnd');
    final outflow = _parseNonNegativeMoney(json['outflow_vnd'], 'outflow_vnd');
    final cashInflow = _parseOptionalNonNegativeMoney(json, 'cash_inflow_vnd');
    final cashOutflow = _parseOptionalNonNegativeMoney(
      json,
      'cash_outflow_vnd',
    );
    final bankInflow = _parseOptionalNonNegativeMoney(json, 'bank_inflow_vnd');
    final bankOutflow = _parseOptionalNonNegativeMoney(
      json,
      'bank_outflow_vnd',
    );
    final otherInflow = _parseOptionalNonNegativeMoney(
      json,
      'other_inflow_vnd',
    );
    final otherOutflow = _parseOptionalNonNegativeMoney(
      json,
      'other_outflow_vnd',
    );
    return CashflowDay(
      date: validDate,
      inflowVnd: inflow,
      outflowVnd: outflow,
      cashInflowVnd: cashInflow,
      cashOutflowVnd: cashOutflow,
      bankInflowVnd: bankInflow,
      bankOutflowVnd: bankOutflow,
      otherInflowVnd: otherInflow,
      otherOutflowVnd: otherOutflow,
    );
  }

  static final RegExp _isoDatePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  static String _parseValidIsoDate(Object? value) {
    if (value is! String) {
      throw const FormatException(
        'Trường "date" phải có định dạng YYYY-MM-DD hợp lệ.',
      );
    }
    final trimmed = value.trim();
    if (_tryParseStrictIsoDate(trimmed) == null) {
      throw const FormatException(
        'Trường "date" phải có định dạng YYYY-MM-DD hợp lệ.',
      );
    }
    return trimmed;
  }

  static DateTime? _tryParseStrictIsoDate(String value) {
    final match = _isoDatePattern.firstMatch(value);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final parsed = DateTime(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  /// Giới hạn số nguyên an toàn khớp Backend (`Number.MAX_SAFE_INTEGER`, 2^53 - 1).
  static const int maxSafeMoneyVnd = 9007199254740991;
  static const double _maxSafeMoneyVndDouble = 9007199254740991.0;

  static int _parseOptionalNonNegativeMoney(
    Map<String, dynamic> json,
    String field,
  ) {
    if (!json.containsKey(field) || json[field] == null) {
      return 0;
    }
    return _parseNonNegativeMoney(json[field], field);
  }

  static int _parseNonNegativeMoney(Object? value, String field) {
    if (value is int) {
      if (value < 0 || value > maxSafeMoneyVnd) {
        throw FormatException(
          'Trường "$field" phải nằm trong khoảng 0 đến $maxSafeMoneyVnd.',
        );
      }
      return value;
    }
    if (value is double) {
      if (!value.isFinite ||
          value < 0 ||
          value > _maxSafeMoneyVndDouble ||
          value != value.truncateToDouble()) {
        throw FormatException(
          'Trường "$field" phải là số nguyên không âm không vượt quá $maxSafeMoneyVnd.',
        );
      }
      return value.toInt();
    }
    throw FormatException('Trường "$field" phải là số nguyên không âm.');
  }

  final String date;
  final int inflowVnd;
  final int outflowVnd;
  final int cashInflowVnd;
  final int cashOutflowVnd;
  final int bankInflowVnd;
  final int bankOutflowVnd;
  final int otherInflowVnd;
  final int otherOutflowVnd;

  int get netVnd => inflowVnd - outflowVnd;
  int get cashNetVnd => cashInflowVnd - cashOutflowVnd;
  int get bankNetVnd => bankInflowVnd - bankOutflowVnd;
  int get otherNetVnd => otherInflowVnd - otherOutflowVnd;

  bool get hasChannelBreakdown =>
      cashInflowVnd > 0 ||
      cashOutflowVnd > 0 ||
      bankInflowVnd > 0 ||
      bankOutflowVnd > 0 ||
      otherInflowVnd > 0 ||
      otherOutflowVnd > 0;

  bool get isNegative => netVnd < 0;

  DateTime? get parsedDate => _tryParseStrictIsoDate(date);

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is CashflowDay &&
            other.date == date &&
            other.inflowVnd == inflowVnd &&
            other.outflowVnd == outflowVnd &&
            other.cashInflowVnd == cashInflowVnd &&
            other.cashOutflowVnd == cashOutflowVnd &&
            other.bankInflowVnd == bankInflowVnd &&
            other.bankOutflowVnd == bankOutflowVnd &&
            other.otherInflowVnd == otherInflowVnd &&
            other.otherOutflowVnd == otherOutflowVnd;
  }

  @override
  int get hashCode => Object.hash(
    date,
    inflowVnd,
    outflowVnd,
    cashInflowVnd,
    cashOutflowVnd,
    bankInflowVnd,
    bankOutflowVnd,
    otherInflowVnd,
    otherOutflowVnd,
  );
}
