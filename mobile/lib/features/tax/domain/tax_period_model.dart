// ignore_for_file: constant_identifier_names

import 'package:flutter/foundation.dart';

/// Phương pháp tính TNCN theo hợp đồng cũ (deprecated trên GET /tax/periods).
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

/// Phương pháp tính TNCN chuẩn BA vòng 2 trên `/tax/demo/periods/{id}/calculate`
/// và `/tax/demo/periods/{id}/confirm`.
enum SandboxPitMethod {
  RATIO('Tỷ lệ trên doanh thu vượt'),
  INCOME('Theo thu nhập (doanh thu − chi phí)');

  const SandboxPitMethod(this.label);

  final String label;

  static SandboxPitMethod? tryFromCode(String? code) {
    if (code == null) return null;
    for (final method in SandboxPitMethod.values) {
      if (method.name == code) return method;
    }
    return null;
  }
}

/// Kỳ kê khai cho tờ khai lịch sử trước khi dùng app (`POST /tax/demo/prior-declarations`).
enum TaxPriorFilingPeriod {
  MONTH('Theo tháng', 12),
  QUARTER('Theo quý', 4),
  YEAR('Theo năm', 1);

  const TaxPriorFilingPeriod(this.label, this.maxPeriodNumber);

  final String label;
  final int maxPeriodNumber;
}

/// Dữ liệu đầu vào nhập kỳ thuế lịch sử (`TaxPriorDeclarationInput`).
@immutable
class TaxPriorDeclarationInput {
  const TaxPriorDeclarationInput({
    required this.taxYear,
    required this.filingPeriod,
    required this.periodNumber,
    required this.revenueBySector,
    required this.eligibleExpenseVnd,
    required this.vatDeclaredVnd,
    required this.pitDeclaredVnd,
    this.declarationReference,
    this.declarationImageUrl,
  });

  final int taxYear;
  final TaxPriorFilingPeriod filingPeriod;
  final int periodNumber;
  final Map<String, int> revenueBySector;
  final int eligibleExpenseVnd;
  final int vatDeclaredVnd;
  final int pitDeclaredVnd;
  final String? declarationReference;
  final String? declarationImageUrl;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'tax_year': taxYear,
      'filing_period': filingPeriod.name,
      'period_number': periodNumber,
      'revenue_by_sector': revenueBySector,
      'eligible_expense_vnd': eligibleExpenseVnd,
      'vat_declared_vnd': vatDeclaredVnd,
      'pit_declared_vnd': pitDeclaredVnd,
    };
    final trimmedRef = declarationReference?.trim();
    if (trimmedRef != null && trimmedRef.isNotEmpty) {
      map['declaration_reference'] = trimmedRef;
    }
    final trimmedUrl = declarationImageUrl?.trim();
    if (trimmedUrl != null && trimmedUrl.isNotEmpty) {
      map['declaration_image_url'] = trimmedUrl;
    }
    return map;
  }
}

/// Kết quả tạo kỳ thuế lịch sử bản demo (`201 Created`).
@immutable
class TaxPriorDeclarationResult {
  const TaxPriorDeclarationResult({
    required this.id,
    required this.periodLabel,
    required this.startDate,
    required this.endDate,
    required this.createdAt,
    this.official = false,
  });

  factory TaxPriorDeclarationResult.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final periodLabel = json['period_label'];
    final startDate = json['start_date'];
    final endDate = json['end_date'];
    final createdAt = json['created_at'];
    if (id is! String ||
        periodLabel is! String ||
        startDate is! String ||
        endDate is! String ||
        createdAt is! String) {
      throw const FormatException('Phản hồi lưu kỳ thuế lịch sử không hợp lệ.');
    }
    return TaxPriorDeclarationResult(
      id: id,
      periodLabel: periodLabel,
      startDate: startDate,
      endDate: endDate,
      createdAt: createdAt,
      official: json['official'] as bool? ?? false,
    );
  }

  final String id;
  final String periodLabel;
  final String startDate;
  final String endDate;
  final String createdAt;
  final bool official;
}

@immutable
class TaxExcludedExpense {
  const TaxExcludedExpense({
    required this.id,
    required this.reason,
    required this.needsInformation,
    required this.amountVnd,
  });

  factory TaxExcludedExpense.fromJson(Map<String, dynamic> json) {
    return TaxExcludedExpense(
      id: json['id'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
      needsInformation: json['needs_information'] as bool? ?? false,
      amountVnd: _readInt(json['amount_vnd']) ?? 0,
    );
  }

  final String id;
  final String reason;
  final bool needsInformation;
  final int amountVnd;
}

@immutable
class TaxExpenseReview {
  const TaxExpenseReview({
    required this.excludedExpenses,
    required this.excludedExpenseTotalVnd,
    required this.needsInformationCount,
    required this.warnings,
  });

  factory TaxExpenseReview.fromJson(Map<String, dynamic> json) {
    final rawExcluded = json['excluded_expenses'];
    final excluded = rawExcluded is List
        ? rawExcluded
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (item) => TaxExcludedExpense.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false)
        : const <TaxExcludedExpense>[];
    final rawWarnings = json['warnings'];
    final warnings = rawWarnings is List
        ? rawWarnings.whereType<String>().toList(growable: false)
        : const <String>[];
    return TaxExpenseReview(
      excludedExpenses: excluded,
      excludedExpenseTotalVnd:
          _readInt(json['excluded_expense_total_vnd']) ?? 0,
      needsInformationCount: _readInt(json['needs_information_count']) ?? 0,
      warnings: warnings,
    );
  }

  final List<TaxExcludedExpense> excludedExpenses;
  final int excludedExpenseTotalVnd;
  final int needsInformationCount;
  final List<String> warnings;

  bool get hasIssues =>
      needsInformationCount > 0 ||
      excludedExpenses.isNotEmpty ||
      warnings.isNotEmpty;

  bool get hasNoRecordedExpensesWarning =>
      warnings.contains('NO_RECORDED_EXPENSES');
}

@immutable
class TaxSectorCalculation {
  const TaxSectorCalculation({
    required this.industryGroup,
    required this.periodRevenueVnd,
    required this.revenueYtdVnd,
    required this.eligibleExpenseYtdVnd,
    required this.allocatedThresholdVnd,
    this.vatPeriodVnd,
    this.vatYtdVnd,
    this.pitBaseYtdVnd,
    this.pitYtdVnd,
    this.lossYtdVnd = 0,
    this.lossCarryforwardVnd = 0,
  });

  factory TaxSectorCalculation.fromJson(Map<String, dynamic> json) {
    return TaxSectorCalculation(
      industryGroup: json['industry_group'] as String? ?? 'OTHER',
      periodRevenueVnd: _readInt(json['period_revenue_vnd']) ?? 0,
      revenueYtdVnd: _readInt(json['revenue_ytd_vnd']) ?? 0,
      eligibleExpenseYtdVnd: _readInt(json['eligible_expense_ytd_vnd']) ?? 0,
      allocatedThresholdVnd: _readInt(json['allocated_threshold_vnd']) ?? 0,
      vatPeriodVnd: _readInt(json['vat_period_vnd']),
      vatYtdVnd: _readInt(json['vat_ytd_vnd']),
      pitBaseYtdVnd: _readInt(json['pit_base_ytd_vnd']),
      pitYtdVnd: _readInt(json['pit_ytd_vnd']),
      lossYtdVnd: _readInt(json['loss_ytd_vnd']) ?? 0,
      lossCarryforwardVnd: _readInt(json['loss_carryforward_vnd']) ?? 0,
    );
  }

  final String industryGroup;
  final int periodRevenueVnd;
  final int revenueYtdVnd;
  final int eligibleExpenseYtdVnd;
  final int allocatedThresholdVnd;
  final int? vatPeriodVnd;
  final int? vatYtdVnd;
  final int? pitBaseYtdVnd;
  final int? pitYtdVnd;
  final int lossYtdVnd;
  final int lossCarryforwardVnd;
}

@immutable
class TaxDraftCalculation {
  const TaxDraftCalculation({
    required this.parameterVersion,
    required this.status,
    required this.official,
    required this.bracketCode,
    required this.pitMethod,
    required this.revenueYtdVnd,
    required this.eligibleExpenseYtdVnd,
    required this.pitYtdVnd,
    required this.previouslyDeclaredVatVnd,
    required this.previouslyDeclaredPitVnd,
    required this.vatDueVnd,
    required this.pitDueVnd,
    this.vatPeriodVnd,
    this.vatYtdVnd,
    this.annualPitSettlement = false,
    this.vatThresholdCrossedBeforePeriod = false,
    this.activityLines = const [],
  });

  factory TaxDraftCalculation.fromJson(Map<String, dynamic> json) {
    final rawLines = json['activity_lines'];
    final lines = rawLines is List
        ? rawLines
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (item) => TaxSectorCalculation.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false)
        : const <TaxSectorCalculation>[];
    return TaxDraftCalculation(
      parameterVersion: json['parameter_version'] as String? ?? '',
      status: json['status'] as String? ?? 'DRAFT_UNVERIFIED',
      official: json['official'] as bool? ?? false,
      bracketCode: json['bracket_code'] as String? ?? 'B0',
      pitMethod: json['pit_method'] as String? ?? 'NONE',
      revenueYtdVnd: _readInt(json['revenue_ytd_vnd']) ?? 0,
      eligibleExpenseYtdVnd: _readInt(json['eligible_expense_ytd_vnd']) ?? 0,
      vatPeriodVnd: _readInt(json['vat_period_vnd']),
      vatYtdVnd: _readInt(json['vat_ytd_vnd']),
      pitYtdVnd: _readInt(json['pit_ytd_vnd']) ?? 0,
      previouslyDeclaredVatVnd:
          _readInt(json['previously_declared_vat_vnd']) ?? 0,
      previouslyDeclaredPitVnd:
          _readInt(json['previously_declared_pit_vnd']) ?? 0,
      vatDueVnd: _readInt(json['vat_due_vnd']),
      pitDueVnd: _readInt(json['pit_due_vnd']) ?? 0,
      annualPitSettlement: json['annual_pit_settlement'] as bool? ?? false,
      vatThresholdCrossedBeforePeriod:
          json['vat_threshold_crossed_before_period'] as bool? ?? false,
      activityLines: lines,
    );
  }

  final String parameterVersion;
  final String status;
  final bool official;
  final String bracketCode;
  final String pitMethod;
  final int revenueYtdVnd;
  final int eligibleExpenseYtdVnd;
  final int? vatPeriodVnd;
  final int? vatYtdVnd;
  final int pitYtdVnd;
  final int previouslyDeclaredVatVnd;
  final int previouslyDeclaredPitVnd;
  final int? vatDueVnd;
  final int pitDueVnd;
  final bool annualPitSettlement;
  final bool vatThresholdCrossedBeforePeriod;
  final List<TaxSectorCalculation> activityLines;

  int get totalDueVnd => (vatDueVnd ?? 0) + pitDueVnd;
}

@immutable
class TaxDemoCalculationResult {
  const TaxDemoCalculationResult({
    required this.periodId,
    required this.status,
    required this.official,
    required this.calculation,
    this.parameterId,
    this.parameterVersion,
    this.sourceRevision,
    this.stale = false,
    this.confirmed = false,
    this.confirmedAt,
    this.expenseReview,
  });

  factory TaxDemoCalculationResult.fromJson(Map<String, dynamic> json) {
    final rawCalculation = json['calculation'];
    if (rawCalculation is! Map) {
      throw const FormatException(
        'Phản hồi tính thuế thiếu trường calculation.',
      );
    }
    final rawReview = json['expense_review'];
    return TaxDemoCalculationResult(
      periodId: json['period_id'] as String? ?? '',
      parameterId: json['parameter_id'] as String?,
      parameterVersion: json['parameter_version'] as String?,
      sourceRevision: json['source_revision'] as String?,
      status: json['status'] as String? ?? 'DRAFT_PREVIEW',
      official: json['official'] as bool? ?? false,
      stale: json['stale'] as bool? ?? false,
      confirmed: json['confirmed'] as bool? ?? false,
      confirmedAt: json['confirmed_at'] as String?,
      expenseReview: rawReview is Map
          ? TaxExpenseReview.fromJson(Map<String, dynamic>.from(rawReview))
          : null,
      calculation: TaxDraftCalculation.fromJson(
        Map<String, dynamic>.from(rawCalculation),
      ),
    );
  }

  factory TaxDemoCalculationResult.fromConfirmedPeriod(TaxPeriodResult period) {
    final revenueYtd = period.ytdRevenueVnd ?? period.revenueVnd ?? 0;
    final bracketCode = revenueYtd <= 1000000000
        ? 'B0'
        : revenueYtd <= 3000000000
        ? 'B1'
        : revenueYtd <= 50000000000
        ? 'B2'
        : 'B3';
    return TaxDemoCalculationResult(
      periodId: period.id,
      parameterId: period.paramSetId,
      parameterVersion: period.parameterVersion,
      status: period.confirmationStatus ?? period.status,
      official: period.official,
      confirmed: period.isClosedForDemo,
      confirmedAt: period.confirmedAt,
      calculation: TaxDraftCalculation(
        parameterVersion: period.parameterVersion ?? '',
        status: period.paramStatus ?? 'DRAFT_UNVERIFIED',
        official: period.official,
        bracketCode: bracketCode,
        pitMethod: period.pitMethod ?? 'NONE',
        revenueYtdVnd: revenueYtd,
        eligibleExpenseYtdVnd: 0,
        vatPeriodVnd: period.vatVnd,
        vatYtdVnd: period.vatVnd,
        pitYtdVnd: period.pitVnd ?? 0,
        previouslyDeclaredVatVnd: 0,
        previouslyDeclaredPitVnd: 0,
        vatDueVnd: period.vatVnd,
        pitDueVnd: period.pitVnd ?? 0,
        activityLines: period.activityLines,
      ),
    );
  }

  final String periodId;
  final String? parameterId;
  final String? parameterVersion;
  final String? sourceRevision;
  final String status;
  final bool official;
  final bool stale;
  final bool confirmed;
  final String? confirmedAt;
  final TaxExpenseReview? expenseReview;
  final TaxDraftCalculation calculation;

  bool get isDemoConfirmed => confirmed || status == 'DEMO_CONFIRMED';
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
    this.ytdRevenueVnd,
    this.vatVnd,
    this.pitVnd,
    this.method,
    this.pitMethod,
    this.paramSetId,
    this.parameterVersion,
    this.confirmationStatus,
    this.confirmedAt,
    this.confirmedBy,
    this.paramStatus,
    this.official = false,
    this.activityLines = const [],
  });

  factory TaxPeriodResult.fromJson(Map<String, dynamic> json) {
    final rawLines = json['activity_lines'];
    final lines = rawLines is List
        ? rawLines
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (item) => TaxSectorCalculation.fromJson(
                  Map<String, dynamic>.from(item),
                ),
              )
              .toList(growable: false)
        : const <TaxSectorCalculation>[];
    return TaxPeriodResult(
      id: json['id'] as String,
      label: json['label'] as String,
      startDate: json['start_date'] as String,
      endDate: json['end_date'] as String,
      revenueVnd: _readInt(json['revenue_vnd']),
      ytdRevenueVnd: _readInt(json['ytd_revenue_vnd']),
      vatVnd: _readInt(json['vat_vnd']),
      pitVnd: _readInt(json['pit_vnd']),
      method: PitMethodApi.tryFromCode(json['method'] as String?),
      pitMethod: json['pit_method'] as String?,
      paramSetId: json['param_set_id'] as String?,
      parameterVersion: json['parameter_version'] as String?,
      confirmationStatus: json['confirmation_status'] as String?,
      confirmedAt: json['confirmed_at'] as String?,
      confirmedBy: json['confirmed_by'] as String?,
      paramStatus: json['param_status'] as String?,
      official: json['official'] as bool? ?? false,
      status: json['status'] as String,
      activityLines: lines,
    );
  }

  final String id;
  final String label;
  final String startDate;
  final String endDate;
  final int? revenueVnd;
  final int? ytdRevenueVnd;
  final int? vatVnd;
  final int? pitVnd;
  final PitMethodApi? method;
  final String? pitMethod;
  final String? paramSetId;
  final String? parameterVersion;
  final String? confirmationStatus;
  final String? confirmedAt;
  final String? confirmedBy;
  final String? paramStatus;
  final bool official;
  final String status;
  final List<TaxSectorCalculation> activityLines;

  bool get isLocked => status == 'CONFIRMED';

  bool get isDemoConfirmed => confirmationStatus == 'DEMO_CONFIRMED';

  bool get isClosedForDemo => isLocked || isDemoConfirmed;

  int get totalTaxVnd => (vatVnd ?? 0) + (pitVnd ?? 0);
}

int? _readInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is double && raw.isFinite && raw == raw.truncateToDouble()) {
    return raw.toInt();
  }
  return null;
}
