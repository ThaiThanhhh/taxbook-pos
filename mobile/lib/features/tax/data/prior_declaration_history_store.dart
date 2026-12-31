import 'dart:async';
import 'dart:convert';

import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bản lưu cục bộ một kỳ thuế lịch sử đã nhập thành công qua
/// `POST /tax/demo/prior-declarations` để chủ hộ xem lại ngay trên M-72.
@immutable
class SavedPriorDeclaration {
  const SavedPriorDeclaration({
    required this.id,
    required this.periodLabel,
    required this.startDate,
    required this.endDate,
    required this.totalRevenueVnd,
    required this.eligibleExpenseVnd,
    required this.vatDeclaredVnd,
    required this.pitDeclaredVnd,
    this.declarationReference,
  });

  factory SavedPriorDeclaration.fromImport({
    required TaxPriorDeclarationInput input,
    required TaxPriorDeclarationResult result,
  }) {
    final totalRevenue = input.revenueBySector.values.fold<int>(
      0,
      (sum, v) => sum + v,
    );
    return SavedPriorDeclaration(
      id: result.id,
      periodLabel: result.periodLabel,
      startDate: result.startDate,
      endDate: result.endDate,
      totalRevenueVnd: totalRevenue,
      eligibleExpenseVnd: input.eligibleExpenseVnd,
      vatDeclaredVnd: input.vatDeclaredVnd,
      pitDeclaredVnd: input.pitDeclaredVnd,
      declarationReference: input.declarationReference,
    );
  }

  factory SavedPriorDeclaration.fromJson(Map<String, dynamic> json) {
    return SavedPriorDeclaration(
      id: json['id'] as String? ?? '',
      periodLabel: json['period_label'] as String? ?? '',
      startDate: json['start_date'] as String? ?? '',
      endDate: json['end_date'] as String? ?? '',
      totalRevenueVnd: (json['total_revenue_vnd'] as num?)?.toInt() ?? 0,
      eligibleExpenseVnd: (json['eligible_expense_vnd'] as num?)?.toInt() ?? 0,
      vatDeclaredVnd: (json['vat_declared_vnd'] as num?)?.toInt() ?? 0,
      pitDeclaredVnd: (json['pit_declared_vnd'] as num?)?.toInt() ?? 0,
      declarationReference: json['declaration_reference'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'period_label': periodLabel,
    'start_date': startDate,
    'end_date': endDate,
    'total_revenue_vnd': totalRevenueVnd,
    'eligible_expense_vnd': eligibleExpenseVnd,
    'vat_declared_vnd': vatDeclaredVnd,
    'pit_declared_vnd': pitDeclaredVnd,
    if (declarationReference != null && declarationReference!.isNotEmpty)
      'declaration_reference': declarationReference,
  };

  final String id;
  final String periodLabel;
  final String startDate;
  final String endDate;
  final int totalRevenueVnd;
  final int eligibleExpenseVnd;
  final int vatDeclaredVnd;
  final int pitDeclaredVnd;
  final String? declarationReference;
}

class PriorDeclarationHistoryNotifier
    extends AsyncNotifier<List<SavedPriorDeclaration>> {
  static const String _storageKey = 'prior_declarations_history_v1';

  @override
  Future<List<SavedPriorDeclaration>> build() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (item) =>
                SavedPriorDeclaration.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  void record(SavedPriorDeclaration item) {
    final current = state.value ?? const <SavedPriorDeclaration>[];
    final next = <SavedPriorDeclaration>[
      item,
      ...current.where(
        (existing) =>
            existing.id != item.id && existing.periodLabel != item.periodLabel,
      ),
    ];
    state = AsyncData(next);
    unawaited(_persist(next));
  }

  Future<void> _persist(List<SavedPriorDeclaration> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey,
        jsonEncode(items.map((e) => e.toJson()).toList()),
      );
    } catch (_) {
      // Bỏ qua lỗi lưu cache cục bộ (dữ liệu gốc đã lưu trên máy chủ).
    }
  }
}

final priorDeclarationHistoryProvider =
    AsyncNotifierProvider<
      PriorDeclarationHistoryNotifier,
      List<SavedPriorDeclaration>
    >(PriorDeclarationHistoryNotifier.new);
