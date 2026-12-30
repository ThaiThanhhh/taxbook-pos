import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/ledger/data/bank_match_outbox.dart';
import 'package:dt13_pos/features/ledger/domain/bank_statement_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BankStatementRepositoryException implements Exception {
  const BankStatementRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class BankStatementRepository {
  BankStatementRepository(this._api, {this.outbox, DateTime Function()? nowUtc})
    : _nowUtc = nowUtc ?? DateTime.now;

  final ApiClient _api;
  final BankMatchOutbox? outbox;
  final DateTime Function() _nowUtc;
  static const Duration _requestTimeout = Duration(seconds: 3);
  final Map<String, BankLine> _knownLines = {};
  final Set<String> _serverKnownIds = {};
  final List<BankLine> _offlineLines = _demoLines();
  Future<void>? _flushInFlight;

  Future<BankImportResult> importCsv(Uint8List bytes, String filename) async {
    try {
      final response = await _api
          .post<Object?>(
            '/bank-statements/import',
            data: FormData.fromMap({
              'file': MultipartFile.fromBytes(bytes, filename: filename),
            }),
            options: Options(contentType: 'multipart/form-data'),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Phản hồi nhập sao kê không hợp lệ.');
      }
      final imported = data['imported'];
      final unmatched = data['unmatched'];
      if (imported is! num || unmatched is! num) {
        throw const FormatException('Thiếu số liệu kết quả nhập sao kê.');
      }
      return BankImportResult(
        importedCount: imported.toInt(),
        errorCount: unmatched.toInt(),
        isOfflineFallback: false,
      );
    } on TimeoutException {
      return const BankImportResult(
        importedCount: 0,
        errorCount: 0,
        isOfflineFallback: true,
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 422 ||
          error.response?.statusCode == 400) {
        final detail = _extractValidationDetail(error.response?.data);
        throw BankStatementRepositoryException(
          detail == null
              ? 'Tệp CSV chưa đúng định dạng chuẩn (cột bắt buộc: txn_date,amount_vnd,description).'
              : 'Tệp CSV chưa đúng định dạng ($detail).',
        );
      }
      if (!_shouldUseOfflineFallback(error)) rethrow;
      return const BankImportResult(
        importedCount: 0,
        errorCount: 0,
        isOfflineFallback: true,
      );
    }
  }

  String? _extractValidationDetail(Object? data) {
    if (data is! Map) return null;
    final err = data['error'] is Map ? data['error'] as Map : data;
    final details = err['details'];
    if (details is List && details.isNotEmpty && details.first is Map) {
      final first = details.first as Map;
      final field = first['field']?.toString();
      final reason = first['reason']?.toString();
      if (field != null && reason != null) return '$field: $reason';
      if (reason != null) return reason;
    }
    final msg = err['message']?.toString();
    if (msg != null && msg.isNotEmpty && msg != 'Invalid input') return msg;
    return null;
  }

  Future<BankStatementMatchResult> listMatches({String? status}) async {
    try {
      await flushPendingActions();
      final response = await _api
          .get<Map<String, dynamic>>(
            '/bank-statements/matches',
            queryParameters: status == null ? null : {'status': status},
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data == null || data['items'] is! List) {
        throw const FormatException('Phản hồi danh sách sao kê không hợp lệ.');
      }
      final items = (data['items'] as List)
          .map((item) {
            if (item is! Map) {
              throw const FormatException('Dòng sao kê không hợp lệ.');
            }
            return BankLine.fromJson(Map<String, dynamic>.from(item));
          })
          .toList(growable: false);
      for (final item in items) {
        _knownLines[item.id] = item;
        _serverKnownIds.add(item.id);
      }
      return BankStatementMatchResult(items: items, isOfflineFallback: false);
    } on TimeoutException {
      return _offlineMatches(status: status);
    } on DioException catch (error) {
      if (!_shouldUseOfflineFallback(error)) rethrow;
      return _offlineMatches(status: status);
    }
  }

  BankStatementMatchResult _offlineMatches({String? status}) {
    final items = _offlineLines
        .where((line) => status == null || line.status == status)
        .toList(growable: false);
    for (final item in items) {
      _knownLines[item.id] = item;
    }
    return BankStatementMatchResult(items: items, isOfflineFallback: true);
  }

  Future<BankLine> matchLine(
    String lineId, {
    required bool matched,
    required String idempotencyKey,
  }) async {
    final line = _knownLines[lineId];
    if (line == null) {
      throw StateError('Không tìm thấy dòng sao kê cần đối soát.');
    }
    final action = matched ? 'CONFIRM' : 'UNMATCH';
    final ledgerId = line.suggestedLedgerId ?? line.matchedLedgerId;
    if (matched && (ledgerId == null || ledgerId.isEmpty)) {
      throw StateError('Dòng sao kê chưa có bút toán gợi ý để chốt khớp.');
    }

    final payload = {'action': action, if (matched) 'ledger_id': ledgerId};
    try {
      final response = await _api
          .post<Map<String, dynamic>>(
            '/bank-statements/${Uri.encodeComponent(lineId)}/match',
            data: payload,
            options: Options(headers: {'Idempotency-Key': idempotencyKey}),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data == null) {
        throw const FormatException('Phản hồi đối soát sao kê bị thiếu.');
      }
      final updated = BankLine.fromJson(data);
      _knownLines[lineId] = updated;
      return updated;
    } on TimeoutException {
      return _queuePendingOrThrow(
        line,
        lineId: lineId,
        idempotencyKey: idempotencyKey,
        payload: payload,
      );
    } on DioException catch (error) {
      if (_shouldUseOfflineFallback(error)) {
        return _queuePendingOrThrow(
          line,
          lineId: lineId,
          idempotencyKey: idempotencyKey,
          payload: payload,
        );
      }
      throw _toMatchException(error);
    }
  }

  Future<BankLine> _queuePendingOrThrow(
    BankLine line, {
    required String lineId,
    required String idempotencyKey,
    required Map<String, Object?> payload,
  }) async {
    final queue = outbox;
    if (queue == null || !_serverKnownIds.contains(lineId)) {
      throw const BankStatementRepositoryException(
        'Mất kết nối máy chủ. Chưa lưu được đối soát — bấm thử lại khi có mạng.',
      );
    }
    await queue.enqueue(
      idempotencyKey: idempotencyKey,
      lineId: lineId,
      payloadJson: jsonEncode(payload),
      createdAt: _nowUtc().toUtc().toIso8601String(),
    );
    final pending = line.copyWith(syncPending: true);
    _knownLines[lineId] = pending;
    return pending;
  }

  /// Replay is safe across restarts: the saved request body and key are reused.
  /// Retryable failures remain queued; terminal conflicts are retained for review.
  Future<void> flushPendingActions() async {
    final inFlight = _flushInFlight;
    if (inFlight != null) return inFlight;
    final work = _drainPendingActions();
    _flushInFlight = work;
    try {
      await work;
    } finally {
      _flushInFlight = null;
    }
  }

  bool isServerKnown(String lineId) => _serverKnownIds.contains(lineId);

  Future<void> _drainPendingActions() async {
    final queue = outbox;
    if (queue == null) return;
    for (final action in await queue.takePending()) {
      try {
        final response = await _api
            .post<Map<String, dynamic>>(
              '/bank-statements/${Uri.encodeComponent(action.lineId)}/match',
              data: jsonDecode(action.payloadJson),
              options: Options(
                headers: {'Idempotency-Key': action.idempotencyKey},
              ),
            )
            .timeout(_requestTimeout);
        if (response.data == null) break;
        final updated = BankLine.fromJson(response.data!);
        _knownLines[action.lineId] = updated;
        await queue.markDone(action.idempotencyKey);
      } on DioException catch (error) {
        final status = error.response?.statusCode;
        if (status == 400 || status == 404 || status == 409 || status == 422) {
          await queue.markConflict(
            action.idempotencyKey,
            'http_$status',
          );
          continue;
        }
        break;
      } on TimeoutException {
        break;
      } on FormatException {
        break;
      }
    }
  }

  BankLine matchOfflineLine(String lineId, {required bool matched}) {
    final line = _knownLines[lineId];
    if (line == null) {
      throw StateError('Không tìm thấy dòng sao kê cần đối soát.');
    }
    return _updateLineLocally(lineId, line, matched: matched);
  }

  BankLine _updateLineLocally(
    String lineId,
    BankLine line, {
    required bool matched,
  }) {
    final ledgerId = line.suggestedLedgerId ?? line.matchedLedgerId;
    if (matched && (ledgerId == null || ledgerId.isEmpty)) {
      throw StateError('Dòng sao kê chưa có bút toán gợi ý để chốt khớp.');
    }
    final updated = line.copyWith(
      status: matched ? 'MATCHED' : 'UNMATCHED',
      isAutoMatched: false,
      matchedLedgerId: matched ? ledgerId : null,
      clearMatchedLedgerId: !matched,
    );
    _knownLines[lineId] = updated;
    final index = _offlineLines.indexWhere((item) => item.id == lineId);
    if (index >= 0) _offlineLines[index] = updated;
    return updated;
  }

  bool _shouldUseOfflineFallback(DioException error) {
    final statusCode = error.response?.statusCode;
    return statusCode == null || statusCode == 408 || statusCode == 429 ||
        statusCode >= 500 ||
        error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout;
  }

  BankStatementRepositoryException _toMatchException(DioException error) {
    final statusCode = error.response?.statusCode;
    if (statusCode == 409) {
      return const BankStatementRepositoryException(
        'Không thể cập nhật đối soát do kỳ kế toán đã khóa hoặc dữ liệu xung đột (409).',
      );
    }
    if (statusCode == 422) {
      return const BankStatementRepositoryException(
        'Thông tin đối soát không hợp lệ (422). Vui lòng kiểm tra lại.',
      );
    }
    if (statusCode == 403) {
      return const BankStatementRepositoryException(
        'Chỉ chủ hộ hoặc kế toán mới được đối soát sao kê.',
      );
    }
    if (statusCode == 401) {
      return const BankStatementRepositoryException(
        'Phiên làm việc đã hết hạn.',
      );
    }
    return BankStatementRepositoryException(
      'Không thể cập nhật đối soát (lỗi máy chủ $statusCode).',
    );
  }
}

List<BankLine> _demoLines() {
  final today = DateTime.now();
  final date =
      '${today.year.toString().padLeft(4, '0')}-'
      '${today.month.toString().padLeft(2, '0')}-'
      '${today.day.toString().padLeft(2, '0')}';
  return [
    BankLine(
      id: 'offline-bank-1',
      date: date,
      amountVnd: 1250000,
      description: 'Thanh toán đơn hàng mẫu',
      status: 'MATCHED',
      suggestedEntryTitle: 'Bán hàng',
      isAutoMatched: true,
      suggestedLedgerId: 'offline-ledger-1',
      matchedLedgerId: 'offline-ledger-1',
    ),
    BankLine(
      id: 'offline-bank-2',
      date: date,
      amountVnd: -350000,
      description: 'Mua vật tư mẫu',
      status: 'UNMATCHED',
      suggestedEntryTitle: 'Chi phí vật tư',
      suggestedLedgerId: 'offline-ledger-2',
    ),
  ];
}

Duration? _noRetry(int retryCount, Object error) => null;

final bankStatementRepositoryProvider = Provider<BankStatementRepository>((
  ref,
) {
  return BankStatementRepository(
    ref.watch(apiClientProvider),
    outbox: BankMatchOutbox(ref.watch(appDatabaseProvider)),
  );
});

final bankStatementMatchesProvider =
    FutureProvider.family<BankStatementMatchResult, String?>((ref, status) {
      return ref
          .watch(bankStatementRepositoryProvider)
          .listMatches(status: status);
    }, retry: _noRetry);
