// ignore_for_file: constant_identifier_names

import 'package:flutter/foundation.dart';

enum PitMethodApi {
  RATIO_REVENUE,
  PROFIT_15;

  static PitMethodApi? tryFromCode(String? code) {
    if (code == null) return null;
    for (final method in PitMethodApi.values) {
      if (method.name == code) return method;
    }
    return null;
  }
}

@immutable
class TaxPeriodResult {
  const TaxPeriodResult({
    required this.id,
    required this.label,
    required this.startDate,
    required this.endDate,
    required this.status,
    this.revenueVnd,
    this.vatVnd,
    this.pitVnd,
    this.method,
    this.paramSetId,
  });

  factory TaxPeriodResult.fromJson(Map<String, dynamic> json) {
    return TaxPeriodResult(
      id: json['id'] as String,
      label: json['label'] as String,
      startDate: json['start_date'] as String,
      endDate: json['end_date'] as String,
      revenueVnd: json['revenue_vnd'] as int?,
      vatVnd: json['vat_vnd'] as int?,
      pitVnd: json['pit_vnd'] as int?,
      method: PitMethodApi.tryFromCode(json['method'] as String?),
      paramSetId: json['param_set_id'] as String?,
      status: json['status'] as String,
    );
  }

  final String id;
  final String label;
  final String startDate;
  final String endDate;
  final int? revenueVnd;
  final int? vatVnd;
  final int? pitVnd;
  final PitMethodApi? method;
  final String? paramSetId;
  final String status;

  bool get isLocked => status == 'CONFIRMED';

  int get totalTaxVnd => (vatVnd ?? 0) + (pitVnd ?? 0);
}
