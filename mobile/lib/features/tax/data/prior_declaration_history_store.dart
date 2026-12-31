import 'dart:async';
import 'dart:convert';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Key cũ không phân tách hộ/tài khoản — luôn bỏ qua và tự dọn để tránh lộ dữ liệu.
const String legacyPriorDeclarationHistoryKey = 'prior_declarations_history_v1';

/// Tiền tố key cache đã cách ly theo máy chủ + tài khoản + hộ kinh doanh.
const String priorDeclarationHistoryKeyPrefix =
    'prior_declarations_history_v2:';

/// Tạo key lưu trữ riêng cho từng `(apiBaseUrl, accountId, householdId)`.
/// Không đưa `loginId` vào key để chủ hộ đăng nhập lại cùng hộ (với `loginId`
/// mới) vẫn đọc được đầy đủ lịch sử kỳ thuế của chính hộ mình.
String buildPriorDeclarationScopeKey({
  required String apiBaseUrl,
  required String accountId,
  String? householdId,
}) {
  final encoded = base64Url.encode(
    utf8.encode(
      jsonEncode([
        apiBaseUrl.trim(),
        accountId.trim(),
        (householdId ?? '').trim(),
      ]),
    ),
  );
  return '$priorDeclarationHistoryKeyPrefix$encoded';
}

/// Phạm vi cách ly cache lịch sử kỳ thuế cho phiên đang đăng nhập.
/// Trả về `null` khi đã đăng xuất hoặc chưa xác định hộ/tài khoản.
final priorDeclarationHistoryScopeProvider = Provider<String?>((ref) {
  final apiBaseUrl = ref.watch(appEnvProvider.select((env) => env.apiBaseUrl));
  final identity = ref.watch(
    authControllerProvider.select((state) {
      final auth = state.asData?.value;
      if (auth == null || !auth.isSignedIn) return null;
      final accountId = auth.user?.id.trim() ?? '';
      final householdId = auth.householdId?.trim() ?? '';
      if (accountId.isEmpty && householdId.isEmpty) {
        return null;
      }
      return (accountId, householdId);
    }),
  );
  if (identity == null) return null;
  final (accountId, householdId) = identity;
  return buildPriorDeclarationScopeKey(
    apiBaseUrl: apiBaseUrl,
    accountId: accountId,
    householdId: householdId,
  );
});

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
  String? _activeScopeKey;

  @override
  Future<List<SavedPriorDeclaration>> build() async {
    final scopeKey = ref.watch(priorDeclarationHistoryScopeProvider);
    _activeScopeKey = scopeKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(legacyPriorDeclarationHistoryKey)) {
        await prefs.remove(legacyPriorDeclarationHistoryKey);
      }
      if (scopeKey == null || _activeScopeKey != scopeKey) return const [];
      final raw = prefs.getString(scopeKey);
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

  /// Lưu 1 kỳ thuế vừa nhập vào cache của phiên hiện tại.
  /// Nếu truyền [expectedScopeKey] (phiên lúc gửi request) mà phiên hiện tại
  /// đã thay đổi (đăng xuất hoặc sang hộ khác), bỏ qua hoàn toàn để không ghi
  /// đè sang cache hộ mới.
  void record(SavedPriorDeclaration item, {String? expectedScopeKey}) {
    final scopeKey = _activeScopeKey;
    if (scopeKey == null) return;
    if (expectedScopeKey != null && expectedScopeKey != scopeKey) return;
    final current = state.value ?? const <SavedPriorDeclaration>[];
    final next = <SavedPriorDeclaration>[
      item,
      ...current.where(
        (existing) =>
            existing.id != item.id && existing.periodLabel != item.periodLabel,
      ),
    ];
    state = AsyncData(next);
    unawaited(_persist(scopeKey, next));
  }

  Future<void> _persist(
    String scopeKey,
    List<SavedPriorDeclaration> items,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        scopeKey,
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
