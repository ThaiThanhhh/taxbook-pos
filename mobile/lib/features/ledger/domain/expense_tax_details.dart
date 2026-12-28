// ignore_for_file: constant_identifier_names

import 'package:flutter/foundation.dart';

/// Loại chứng từ đi kèm chi phí theo OpenAPI `ExpenseTaxDetails.document_type`.
enum ExpenseDocumentType {
  INVOICE('Hóa đơn'),
  OTHER('Chứng từ khác'),
  NONE('Không có chứng từ');

  const ExpenseDocumentType(this.label);

  final String label;

  static ExpenseDocumentType? tryFromCode(String? code) {
    if (code == null) return null;
    for (final value in ExpenseDocumentType.values) {
      if (value.name == code) return value;
    }
    return null;
  }
}

/// Phân loại chi phí theo OpenAPI `ExpenseTaxDetails.expense_kind`.
enum ExpenseKind {
  ORDINARY('Chi phí kinh doanh thông thường'),
  OWNER_MEMBER_SALARY('Lương chủ hộ / thành viên'),
  FINE('Tiền phạt / vi phạm'),
  PERSONAL('Chi tiêu cá nhân');

  const ExpenseKind(this.label);

  final String label;

  static ExpenseKind? tryFromCode(String? code) {
    if (code == null) return null;
    for (final value in ExpenseKind.values) {
      if (value.name == code) return value;
    }
    return null;
  }
}

/// Thông tin chứng từ & phân loại thuế của khoản chi (`PATCH /expenses/{id}/tax-details`
/// và `POST /expenses/{id}/confirm`).
@immutable
class ExpenseTaxDetails {
  const ExpenseTaxDetails({
    this.businessRelated,
    this.documentType,
    this.documentNumber,
    this.documentImageUrl,
    this.expenseKind,
    this.sectorCode,
  });

  final bool? businessRelated;
  final ExpenseDocumentType? documentType;
  final String? documentNumber;
  final String? documentImageUrl;
  final ExpenseKind? expenseKind;
  final String? sectorCode;

  bool get isEmpty => toJson().isEmpty;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (businessRelated != null) {
      map['business_related'] = businessRelated;
    }
    if (documentType != null) {
      map['document_type'] = documentType!.name;
    }
    final trimmedNumber = documentNumber?.trim();
    if (trimmedNumber != null && trimmedNumber.isNotEmpty) {
      map['document_number'] = trimmedNumber;
    }
    final trimmedImageUrl = documentImageUrl?.trim();
    if (trimmedImageUrl != null && trimmedImageUrl.isNotEmpty) {
      map['document_image_url'] = trimmedImageUrl;
    }
    if (expenseKind != null) {
      map['expense_kind'] = expenseKind!.name;
    }
    final trimmedSector = sectorCode?.trim();
    if (trimmedSector != null && trimmedSector.isNotEmpty) {
      map['sector_code'] = trimmedSector;
    }
    return map;
  }
}
