import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

abstract class TaxPeriodRepository {
  Future<List<TaxPeriodResult>> listTaxPeriods();

  /// Tính thuế bản nháp từ máy chủ qua `POST /tax/demo/periods/{period_id}/calculate`.
  Future<TaxDemoCalculationResult> calculateDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? idempotencyKey,
  });

  /// Chốt kỳ bản demo qua `POST /tax/demo/periods/{period_id}/confirm`.
  Future<TaxDemoCalculationResult> confirmDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? sourceRevision,
    bool acceptExcludedExpenses = false,
    String? idempotencyKey,
  });

  /// Ghi nhận kỳ thuế đã kê khai trước khi dùng app (`POST /tax/demo/prior-declarations`).
  Future<TaxPriorDeclarationResult> importPriorDeclaration(
    TaxPriorDeclarationInput input, {
    String? idempotencyKey,
  });

  Future<bool> checkReturnDraftAvailable(
    String periodId, {
    SandboxPitMethod? pitMethod,
  });

  /// Tải dữ liệu PDF tờ khai nháp (`GET /tax/periods/{id}/return-draft?format=pdf`).
  Future<Uint8List?> downloadReturnDraftPdf(
    String periodId, {
    SandboxPitMethod? pitMethod,
  });
}

class RemoteTaxPeriodRepository implements TaxPeriodRepository {
  const RemoteTaxPeriodRepository(this._apiClient);

  final ApiClient _apiClient;
  static const Uuid _uuid = Uuid();
  static const int maxSafeMoneyVnd = 9007199254740991;
  static const Duration _requestTimeout = Duration(seconds: 5);

  @override
  Future<List<TaxPeriodResult>> listTaxPeriods() async {
    final response = await _apiClient
        .get<dynamic>('/tax/periods')
        .timeout(_requestTimeout);
    final data = response.data;
    if (data is! Map<String, dynamic> || data['items'] is! List) {
      throw const FormatException('Phản hồi danh sách kỳ thuế không hợp lệ.');
    }

    return (data['items'] as List)
        .map((item) {
          if (item is! Map) {
            throw const FormatException('Mục kỳ thuế không hợp lệ.');
          }
          return TaxPeriodResult.fromJson(Map<String, dynamic>.from(item));
        })
        .toList(growable: false);
  }

  @override
  Future<TaxDemoCalculationResult> calculateDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? idempotencyKey,
  }) async {
    final key = _resolveIdempotencyKey(idempotencyKey);
    try {
      final response = await _apiClient
          .post<dynamic>(
            '/tax/demo/periods/${Uri.encodeComponent(periodId)}/calculate',
            data: {'pit_method': pitMethod.name},
            options: Options(headers: {'Idempotency-Key': key}),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Phản hồi tính thuế không hợp lệ.');
      }
      return TaxDemoCalculationResult.fromJson(data);
    } on TimeoutException {
      throw const TaxPeriodRepositoryException(
        'Hết thời gian chờ khi tính thuế. Vui lòng thử lại.',
        isNetworkError: true,
      );
    } on DioException catch (error) {
      throw _mapDioError(error, action: 'tính thuế');
    }
  }

  @override
  Future<TaxDemoCalculationResult> confirmDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? sourceRevision,
    bool acceptExcludedExpenses = false,
    String? idempotencyKey,
  }) async {
    final key = _resolveIdempotencyKey(idempotencyKey);
    final payload = <String, dynamic>{
      'pit_method': pitMethod.name,
      if (acceptExcludedExpenses) 'accept_excluded_expenses': true,
    };
    final trimmedRevision = sourceRevision?.trim();
    if (trimmedRevision != null &&
        RegExp(r'^[0-9]{1,19}$').hasMatch(trimmedRevision)) {
      payload['source_revision'] = trimmedRevision;
    }

    try {
      final response = await _apiClient
          .post<dynamic>(
            '/tax/demo/periods/${Uri.encodeComponent(periodId)}/confirm',
            data: payload,
            options: Options(headers: {'Idempotency-Key': key}),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Phản hồi chốt kỳ thuế không hợp lệ.');
      }
      return TaxDemoCalculationResult.fromJson(data);
    } on TimeoutException {
      throw const TaxPeriodRepositoryException(
        'Không có kết nối mạng; chưa thể chốt kỳ thuế.',
        isNetworkError: true,
      );
    } on DioException catch (error) {
      throw _mapDioError(error, action: 'chốt kỳ thuế');
    }
  }

  @override
  Future<TaxPriorDeclarationResult> importPriorDeclaration(
    TaxPriorDeclarationInput input, {
    String? idempotencyKey,
  }) async {
    if (input.taxYear < 2000 || input.taxYear > 2100) {
      throw const TaxPeriodRepositoryException(
        'Năm tính thuế phải nằm trong khoảng 2000 đến 2100.',
        statusCode: 422,
        errorCode: 'VALIDATION_FAILED',
      );
    }
    if (input.periodNumber < 1 ||
        input.periodNumber > input.filingPeriod.maxPeriodNumber) {
      throw TaxPeriodRepositoryException(
        'Số kỳ không hợp lệ cho ${input.filingPeriod.label.toLowerCase()}.',
        statusCode: 422,
        errorCode: 'VALIDATION_FAILED',
      );
    }
    if (input.revenueBySector.isEmpty) {
      throw const TaxPeriodRepositoryException(
        'Cần nhập doanh thu ít nhất một nhóm ngành.',
        statusCode: 422,
        errorCode: 'VALIDATION_FAILED',
      );
    }
    final allAmounts = <int>[
      ...input.revenueBySector.values,
      input.eligibleExpenseVnd,
      input.vatDeclaredVnd,
      input.pitDeclaredVnd,
    ];
    for (final amount in allAmounts) {
      if (amount < 0 || amount > maxSafeMoneyVnd) {
        throw const TaxPeriodRepositoryException(
          'Số tiền phải là số nguyên không âm và không vượt 9.007.199.254.740.991 ₫.',
          statusCode: 422,
          errorCode: 'VALIDATION_FAILED',
        );
      }
    }
    final hasRef = input.declarationReference?.trim().isNotEmpty == true;
    final hasUrl = input.declarationImageUrl?.trim().isNotEmpty == true;
    if (!hasRef && !hasUrl) {
      throw const TaxPeriodRepositoryException(
        'Cần nhập mã tờ khai hoặc đường dẫn ảnh tờ khai đã nộp.',
        statusCode: 422,
        errorCode: 'VALIDATION_FAILED',
      );
    }

    final key = _resolveIdempotencyKey(idempotencyKey);
    try {
      final response = await _apiClient
          .post<dynamic>(
            '/tax/demo/prior-declarations',
            data: input.toJson(),
            options: Options(headers: {'Idempotency-Key': key}),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException(
          'Phản hồi lưu kỳ thuế lịch sử không hợp lệ.',
        );
      }
      return TaxPriorDeclarationResult.fromJson(data);
    } on TimeoutException {
      throw const TaxPeriodRepositoryException(
        'Không có kết nối mạng; chưa thể lưu kỳ thuế lịch sử.',
        isNetworkError: true,
      );
    } on DioException catch (error) {
      throw _mapDioError(error, action: 'lưu kỳ thuế lịch sử');
    }
  }

  @override
  Future<bool> checkReturnDraftAvailable(
    String periodId, {
    SandboxPitMethod? pitMethod,
  }) async {
    final bytes = await downloadReturnDraftPdf(periodId, pitMethod: pitMethod);
    return bytes != null && bytes.isNotEmpty;
  }

  @override
  Future<Uint8List?> downloadReturnDraftPdf(
    String periodId, {
    SandboxPitMethod? pitMethod,
  }) async {
    try {
      final response = await _apiClient
          .get<List<int>>(
            '/tax/periods/${Uri.encodeComponent(periodId)}/return-draft',
            queryParameters: {
              'format': 'pdf',
              if (pitMethod != null) 'pit_method': pitMethod.name,
            },
            options: Options(responseType: ResponseType.bytes),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (response.statusCode == 200 && data != null && data.isNotEmpty) {
        return Uint8List.fromList(data);
      }
      return null;
    } on TimeoutException {
      throw const TaxPeriodRepositoryException(
        'Hết thời gian chờ khi tải tờ khai nháp PDF.',
        isNetworkError: true,
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return null;
      if (_isNetworkUnavailable(error)) {
        throw const TaxPeriodRepositoryException(
          'Không có kết nối mạng để tải tờ khai nháp PDF.',
          isNetworkError: true,
        );
      }
      throw TaxPeriodRepositoryException(
        'Không thể tải tờ khai nháp PDF. Vui lòng thử lại sau.',
        statusCode: error.response?.statusCode,
      );
    }
  }

  String _resolveIdempotencyKey(String? idempotencyKey) {
    final trimmed = idempotencyKey?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return _uuid.v4();
  }

  TaxPeriodRepositoryException _mapDioError(
    DioException error, {
    required String action,
  }) {
    if (_isNetworkUnavailable(error)) {
      return TaxPeriodRepositoryException(
        'Không có kết nối mạng; chưa thể $action.',
        isNetworkError: true,
      );
    }

    final statusCode = error.response?.statusCode;
    final parsed = _parseErrorEnvelope(error.response?.data);
    final code = parsed.code;
    final serverMessage = parsed.message;
    final missingLabels = parsed.missingPeriodLabels;

    if (statusCode == 401) {
      return const TaxPeriodRepositoryException(
        'Phiên làm việc đã hết hạn. Vui lòng đăng nhập lại.',
        statusCode: 401,
        errorCode: 'UNAUTHENTICATED',
      );
    }
    if (statusCode == 403) {
      return const TaxPeriodRepositoryException(
        'Chỉ chủ hộ hoặc kế toán mới được thực hiện thao tác thuế này.',
        statusCode: 403,
        errorCode: 'FORBIDDEN',
      );
    }
    if (statusCode == 409) {
      if (code == 'TAX_INPUT_UNAVAILABLE') {
        final periodHint = missingLabels.isNotEmpty
            ? ' (${missingLabels.join(', ')})'
            : '';
        return TaxPeriodRepositoryException(
          'Cần chốt kỳ trước$periodHint trước khi $action kỳ này.',
          statusCode: 409,
          errorCode: code,
          missingPeriodLabels: missingLabels,
        );
      }
      if (code == 'TAX_EXPENSE_REVIEW_REQUIRED') {
        return TaxPeriodRepositoryException(
          'Có khoản chi phí thiếu chứng từ cần rà soát trước khi chốt kỳ, '
          'hoặc bạn cần xác nhận chấp nhận loại trừ các khoản chi này.',
          statusCode: 409,
          errorCode: code,
        );
      }
      if (code == 'PERIOD_LOCKED') {
        return const TaxPeriodRepositoryException(
          'Kỳ thuế này đã chốt, không thể chỉnh sửa hoặc chốt lại.',
          statusCode: 409,
          errorCode: 'PERIOD_LOCKED',
        );
      }
      if (code == 'SNAPSHOT_STALE') {
        return const TaxPeriodRepositoryException(
          'Dữ liệu sổ thu chi vừa thay đổi. Vui lòng cập nhật lại trước khi chốt kỳ.',
          statusCode: 409,
          errorCode: 'SNAPSHOT_STALE',
        );
      }
      if (code == 'TAX_PERIOD_OVERLAP') {
        return const TaxPeriodRepositoryException(
          'Kỳ thuế bị trùng lặp hoặc là kỳ quyết toán năm chỉ dùng để xem bản nháp.',
          statusCode: 409,
          errorCode: 'TAX_PERIOD_OVERLAP',
        );
      }
      if (code == 'PARAMETER_MISMATCH') {
        return const TaxPeriodRepositoryException(
          'Hộ doanh thu từ 1 tỷ trở xuống kê khai theo năm thay vì chốt lẻ từng quý.',
          statusCode: 409,
          errorCode: 'PARAMETER_MISMATCH',
        );
      }
      return TaxPeriodRepositoryException(
        serverMessage?.isNotEmpty == true
            ? serverMessage!
            : 'Yêu cầu $action bị xung đột dữ liệu. Vui lòng kiểm tra lại.',
        statusCode: 409,
        errorCode: code,
        missingPeriodLabels: missingLabels,
      );
    }
    if (statusCode == 422) {
      return TaxPeriodRepositoryException(
        serverMessage?.isNotEmpty == true
            ? serverMessage!
            : 'Kỳ hoặc phương pháp tính thuế chưa phù hợp. Hộ trên 1 tỷ cần xem theo quý hoặc chọn phương pháp theo thu nhập.',
        statusCode: 422,
        errorCode: code ?? 'VALIDATION_FAILED',
      );
    }
    if (statusCode == 503) {
      return const TaxPeriodRepositoryException(
        'Tính năng tính thuế tạm thời chưa sẵn sàng. Vui lòng thử lại sau.',
        statusCode: 503,
        errorCode: 'SANDBOX_UNAVAILABLE',
      );
    }
    return TaxPeriodRepositoryException(
      'Không thể $action lúc này. Vui lòng thử lại sau.',
      statusCode: statusCode,
      errorCode: code,
    );
  }

  ({String? code, String? message, List<String> missingPeriodLabels})
  _parseErrorEnvelope(Object? data) {
    if (data is! Map) {
      return (code: null, message: null, missingPeriodLabels: const []);
    }
    final rawError = data['error'] is Map ? data['error'] as Map : data;
    final code = rawError['code'] as String?;
    final message = rawError['message'] as String?;
    final labels = <String>[];
    final details = rawError['details'];
    if (details is List) {
      for (final item in details) {
        if (item is Map) {
          final label =
              item['period_label'] ?? item['periodLabel'] ?? item['label'];
          if (label is String && label.trim().isNotEmpty) {
            labels.add(label.trim());
          }
        }
      }
    }
    return (code: code, message: message, missingPeriodLabels: labels);
  }

  bool _isNetworkUnavailable(DioException error) {
    return error.response == null ||
        error.type == DioExceptionType.connectionError ||
        error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout;
  }
}

class TaxPeriodRepositoryException implements Exception {
  const TaxPeriodRepositoryException(
    this.message, {
    this.statusCode,
    this.errorCode,
    this.missingPeriodLabels = const [],
    this.isNetworkError = false,
  });

  final String message;
  final int? statusCode;
  final String? errorCode;
  final List<String> missingPeriodLabels;
  final bool isNetworkError;

  bool get isTaxInputUnavailable => errorCode == 'TAX_INPUT_UNAVAILABLE';
  bool get isExpenseReviewRequired =>
      errorCode == 'TAX_EXPENSE_REVIEW_REQUIRED';
  bool get isPeriodOverlap => errorCode == 'TAX_PERIOD_OVERLAP';
  bool get isParameterMismatch => errorCode == 'PARAMETER_MISMATCH';

  @override
  String toString() => message;
}

Duration? _noRetry(int retryCount, Object error) => null;

final taxPeriodRepositoryProvider = Provider<TaxPeriodRepository>((ref) {
  return RemoteTaxPeriodRepository(ref.watch(apiClientProvider));
});

final remoteTaxPeriodsProvider = FutureProvider<List<TaxPeriodResult>>((
  ref,
) async {
  return ref.watch(taxPeriodRepositoryProvider).listTaxPeriods();
}, retry: _noRetry);
