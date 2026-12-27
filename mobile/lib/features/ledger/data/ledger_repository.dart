import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

enum LedgerErrorKind {
  forbidden,
  unauthenticated,
  offline,
  periodLocked,
  validationFailed,
  conflict,
  other,
}

class LedgerException implements Exception {
  const LedgerException(this.message, {this.kind = LedgerErrorKind.other});

  final String message;
  final LedgerErrorKind kind;

  @override
  String toString() => message;
}

class LedgerPage {
  const LedgerPage({required this.items, this.nextCursor, bool? hasMore})
    : hasMore = hasMore ?? (nextCursor != null && nextCursor != '');

  final List<LedgerEntry> items;
  final String? nextCursor;
  final bool hasMore;
}

class LedgerRepository {
  LedgerRepository(this._api);

  final ApiClient _api;
  static const Uuid _uuid = Uuid();
  static const int pageSize = 50;
  static const int maxSafeMoneyVnd = 9007199254740991;
  static const Duration _requestTimeout = Duration(seconds: 3);
  static final DateFormat _apiDate = DateFormat('yyyy-MM-dd');
  static const Set<String> _supportedManualPaymentMethods = {
    'CASH',
    'BANK_TRANSFER',
  };

  Future<LedgerPage> getLedgerPage({
    String? book,
    DateTime? from,
    DateTime? to,
    String? cursor,
    int limit = pageSize,
  }) async {
    final queryParams = <String, dynamic>{'limit': limit};
    if (book != null && book.isNotEmpty) queryParams['book'] = book;
    if (from != null) queryParams['from'] = _apiDate.format(from);
    if (to != null) queryParams['to'] = _apiDate.format(to);
    if (cursor != null && cursor.isNotEmpty) queryParams['cursor'] = cursor;

    try {
      final response = await _api
          .get<Map<String, dynamic>>('/ledger', queryParameters: queryParams)
          .timeout(_requestTimeout);
      final data = response.data;
      if (data == null || !data.containsKey('items')) {
        throw const LedgerException(
          'Phản hồi thiếu trường bắt buộc',
          kind: LedgerErrorKind.other,
        );
      }
      final rawItems = data['items'] as List<dynamic>;
      final items = rawItems
          .map((e) => LedgerEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      final rawCursor = data['next_cursor'];
      final nextCursor = rawCursor is String && rawCursor.isNotEmpty
          ? rawCursor
          : null;

      return LedgerPage(items: items, nextCursor: nextCursor);
    } on TimeoutException {
      throw const LedgerException(
        'Cần kết nối mạng để xem sổ thu chi.',
        kind: LedgerErrorKind.offline,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        throw const LedgerException(
          'Cần kết nối mạng để xem sổ thu chi.',
          kind: LedgerErrorKind.offline,
        );
      }
      final statusCode = e.response?.statusCode;
      if (statusCode == 403) {
        throw const LedgerException(
          'Chỉ chủ hộ hoặc kế toán xem được sổ.',
          kind: LedgerErrorKind.forbidden,
        );
      }
      if (statusCode == 401) {
        throw const LedgerException(
          'Phiên làm việc đã hết hạn.',
          kind: LedgerErrorKind.unauthenticated,
        );
      }
      throw LedgerException(
        'Lỗi máy chủ ($statusCode)',
        kind: LedgerErrorKind.other,
      );
    } catch (e) {
      if (e is LedgerException) rethrow;
      throw LedgerException(
        'Lỗi không xác định: $e',
        kind: LedgerErrorKind.other,
      );
    }
  }

  Future<String> createManualExpense({
    required DateTime date,
    required int amountVnd,
    required String category,
    String? vendor,
    String? paymentMethod,
    String? idempotencyKey,
  }) async {
    if (amountVnd <= 0) {
      throw const LedgerException(
        'Số tiền chi phí phải lớn hơn 0.',
        kind: LedgerErrorKind.validationFailed,
      );
    }
    if (amountVnd > maxSafeMoneyVnd) {
      throw const LedgerException(
        'Số tiền chi phí vượt giới hạn cho phép.',
        kind: LedgerErrorKind.validationFailed,
      );
    }
    final trimmedCategory = category.trim();
    if (trimmedCategory.isEmpty) {
      throw const LedgerException(
        'Danh mục chi phí là bắt buộc.',
        kind: LedgerErrorKind.validationFailed,
      );
    }

    final payload = <String, dynamic>{
      'date': _apiDate.format(date),
      'amount_vnd': amountVnd,
      'category': trimmedCategory,
      'source': 'MANUAL',
    };
    final trimmedVendor = vendor?.trim();
    if (trimmedVendor != null && trimmedVendor.isNotEmpty) {
      payload['vendor'] = trimmedVendor;
    }
    final trimmedPaymentMethod = paymentMethod?.trim();
    if (trimmedPaymentMethod != null && trimmedPaymentMethod.isNotEmpty) {
      if (!_supportedManualPaymentMethods.contains(trimmedPaymentMethod)) {
        throw const LedgerException(
          'Phương thức thanh toán không hợp lệ (chỉ hỗ trợ CASH hoặc BANK_TRANSFER).',
          kind: LedgerErrorKind.validationFailed,
        );
      }
      payload['payment_method'] = trimmedPaymentMethod;
    }

    final key = _resolveIdempotencyKey(idempotencyKey);
    try {
      final response = await _api
          .post<Map<String, dynamic>>(
            '/expenses',
            data: payload,
            options: Options(headers: {'Idempotency-Key': key}),
          )
          .timeout(_requestTimeout);
      final expenseId = response.data?['id'];
      if (expenseId is! String || expenseId.isEmpty) {
        throw const LedgerException(
          'Phản hồi tạo chi phí thiếu mã chi phí.',
          kind: LedgerErrorKind.other,
        );
      }
      return expenseId;
    } on TimeoutException {
      throw const LedgerException(
        'Cần kết nối mạng để ghi sổ chi phí.',
        kind: LedgerErrorKind.offline,
      );
    } on DioException catch (e) {
      throw _toLedgerException(e);
    }
  }

  Future<String> createOcrExpense(
    LedgerEntry entry, {
    String? idempotencyKey,
  }) async {
    if (entry.amountVnd <= 0) {
      throw const LedgerException(
        'Số tiền chi phí phải lớn hơn 0.',
        kind: LedgerErrorKind.validationFailed,
      );
    }
    if (entry.amountVnd > maxSafeMoneyVnd) {
      throw const LedgerException(
        'Số tiền chi phí vượt giới hạn cho phép.',
        kind: LedgerErrorKind.validationFailed,
      );
    }
    final category = entry.category;
    if (category == null || category.isEmpty) {
      throw const LedgerException(
        'Danh mục chi phí là bắt buộc.',
        kind: LedgerErrorKind.other,
      );
    }

    final key = _resolveIdempotencyKey(idempotencyKey);
    try {
      final response = await _api
          .post<Map<String, dynamic>>(
            '/expenses',
            data: {
              'date': entry.entryDate,
              'amount_vnd': entry.amountVnd,
              'category': category,
              'source': 'OCR',
            },
            options: Options(headers: {'Idempotency-Key': key}),
          )
          .timeout(_requestTimeout);
      final expenseId = response.data?['id'];
      if (expenseId is! String || expenseId.isEmpty) {
        throw const LedgerException(
          'Phản hồi tạo chi phí thiếu mã chi phí.',
          kind: LedgerErrorKind.other,
        );
      }
      return expenseId;
    } on TimeoutException {
      throw const LedgerException(
        'Cần kết nối mạng để ghi sổ chi phí.',
        kind: LedgerErrorKind.offline,
      );
    } on DioException catch (e) {
      throw _toLedgerException(e);
    }
  }

  Future<void> confirmExpense(
    String expenseId, {
    String? idempotencyKey,
  }) async {
    final key = _resolveIdempotencyKey(idempotencyKey);
    try {
      await _api
          .post<void>(
            '/expenses/${Uri.encodeComponent(expenseId)}/confirm',
            options: Options(headers: {'Idempotency-Key': key}),
          )
          .timeout(_requestTimeout);
    } on TimeoutException {
      throw const LedgerException(
        'Cần kết nối mạng để ghi sổ chi phí.',
        kind: LedgerErrorKind.offline,
      );
    } on DioException catch (e) {
      throw _toLedgerException(e);
    }
  }

  String _resolveIdempotencyKey(String? idempotencyKey) {
    final trimmed = idempotencyKey?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return _uuid.v4();
  }

  LedgerException _toLedgerException(DioException error) {
    if (error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout) {
      return const LedgerException(
        'Cần kết nối mạng để ghi sổ chi phí.',
        kind: LedgerErrorKind.offline,
      );
    }

    final statusCode = error.response?.statusCode;
    if (statusCode == 403) {
      return const LedgerException(
        'Chỉ chủ hộ hoặc kế toán mới được ghi sổ chi phí.',
        kind: LedgerErrorKind.forbidden,
      );
    }
    if (statusCode == 401) {
      return const LedgerException(
        'Phiên làm việc đã hết hạn.',
        kind: LedgerErrorKind.unauthenticated,
      );
    }
    if (statusCode == 409) {
      final errorCode = _extractErrorCode(error.response?.data);
      if (errorCode == 'PERIOD_LOCKED') {
        return const LedgerException(
          'Kỳ kế toán đã khóa, không thể ghi sổ chi phí (PERIOD_LOCKED).',
          kind: LedgerErrorKind.periodLocked,
        );
      }
      return const LedgerException(
        'Yêu cầu chi phí bị xung đột dữ liệu (409). Vui lòng kiểm tra lại.',
        kind: LedgerErrorKind.conflict,
      );
    }
    if (statusCode == 400 || statusCode == 422) {
      return LedgerException(
        'Dữ liệu chi phí chưa hợp lệ ($statusCode). Vui lòng kiểm tra lại thông tin.',
        kind: LedgerErrorKind.validationFailed,
      );
    }
    return LedgerException(
      'Không thể ghi sổ chi phí (lỗi máy chủ $statusCode).',
      kind: LedgerErrorKind.other,
    );
  }

  String? _extractErrorCode(Object? data) {
    if (data is Map) {
      final nested = data['error'];
      if (nested is Map && nested['code'] is String) {
        return nested['code'] as String;
      }
      if (data['code'] is String) return data['code'] as String;
    }
    return null;
  }
}
