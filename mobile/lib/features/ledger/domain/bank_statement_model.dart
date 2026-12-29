import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:flutter/foundation.dart';

@immutable
class BankLine {
  const BankLine({
    required this.id,
    required this.date,
    required this.amountVnd,
    required this.description,
    required this.status,
    this.suggestedEntryTitle,
    this.isAutoMatched = false,
    this.syncPending = false,
    this.suggestedLedgerId,
    this.matchedLedgerId,
  });

  factory BankLine.fromJson(Map<String, dynamic> json) {
    final status = json['status'];
    if (status != 'MATCHED' && status != 'UNMATCHED') {
      throw const FormatException('Trạng thái sao kê không hợp lệ.');
    }
    final date = json['txn_date'] ?? json['date'];
    if (json['id'] is! String || date is! String) {
      throw const FormatException('Dữ liệu dòng sao kê không hợp lệ.');
    }
    final amountVnd = MoneyFormat.parseJsonInt(
      json['amount_vnd'],
      field: 'amount_vnd',
      allowNegative: true,
    );

    final suggestedLedgerId = json['suggested_ledger_id'] as String?;
    final matchedLedgerId = json['matched_ledger_id'] as String?;
    return BankLine(
      id: json['id'] as String,
      date: date,
      amountVnd: amountVnd,
      description: json['description'] as String? ?? '',
      status: status as String,
      suggestedEntryTitle:
          json['suggested_entry_title'] as String? ??
          (suggestedLedgerId == null ? null : 'Bút toán gợi ý'),
      isAutoMatched:
          json['is_auto_matched'] as bool? ??
          (status == 'MATCHED' && matchedLedgerId != null),
      suggestedLedgerId: suggestedLedgerId,
      matchedLedgerId: matchedLedgerId,
    );
  }

  final String id;
  final String date;
  final int amountVnd;
  final String description;
  final String status;
  final String? suggestedEntryTitle;
  final bool isAutoMatched;
  final bool syncPending;
  final String? suggestedLedgerId;
  final String? matchedLedgerId;

  BankLine copyWith({
    String? status,
    bool? isAutoMatched,
    bool? syncPending,
    String? matchedLedgerId,
    bool clearMatchedLedgerId = false,
  }) {
    return BankLine(
      id: id,
      date: date,
      amountVnd: amountVnd,
      description: description,
      status: status ?? this.status,
      suggestedEntryTitle: suggestedEntryTitle,
      isAutoMatched: isAutoMatched ?? this.isAutoMatched,
      syncPending: syncPending ?? this.syncPending,
      suggestedLedgerId: suggestedLedgerId,
      matchedLedgerId: clearMatchedLedgerId
          ? null
          : matchedLedgerId ?? this.matchedLedgerId,
    );
  }
}

@immutable
class BankImportResult {
  const BankImportResult({
    required this.importedCount,
    required this.errorCount,
    required this.isOfflineFallback,
  });

  final int importedCount;
  final int errorCount;
  final bool isOfflineFallback;
}

@immutable
class BankStatementMatchResult {
  const BankStatementMatchResult({
    required this.items,
    required this.isOfflineFallback,
  });

  final List<BankLine> items;
  final bool isOfflineFallback;
}
