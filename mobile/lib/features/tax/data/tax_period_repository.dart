import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

abstract class TaxPeriodRepository {
  Future<List<TaxPeriodResult>> listTaxPeriods();

  Future<TaxPeriodResult> confirmPeriod(
    String periodId, {
    String? idempotencyKey,
  });

  Future<bool> checkReturnDraftAvailable(String periodId);

  Future<TaxPeriodResult> calculateTaxPeriod({
    required String periodId,
    PitMethodApi? pitMethod,
    String? idempotencyKey,
  });
}

class RemoteTaxPeriodRepository implements TaxPeriodRepository {
  const RemoteTaxPeriodRepository(this._apiClient);

  final ApiClient _apiClient;
  static const Uuid _uuid = Uuid();
  static const Duration _requestTimeout = Duration(seconds: 3);

  @override
  Future<TaxPeriodResult> confirmPeriod(
    String periodId, {
    String? idempotencyKey,
  }) async {
    final trimmedKey = idempotencyKey?.trim();
    final key = trimmedKey != null && trimmedKey.isNotEmpty
        ? trimmedKey
        : _uuid.v4();
    try {
      final response = await _apiClient
          .post<dynamic>(
            '/tax/periods/${Uri.encodeComponent(periodId)}/confirm',
            options: Options(headers: {'Idempotency-Key': key}),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Phản hồi chốt kỳ thuế không hợp lệ.');
      }
      return TaxPeriodResult.fromJson(data);
    } on TimeoutException {
      throw const TaxPeriodRepositoryException(
        'Không có kết nối mạng; chưa thể chốt kỳ thuế.',
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 409) {
        throw const TaxPeriodRepositoryException(
          'Kỳ thuế này đã chốt, không thể chỉnh sửa hoặc chốt lại (PERIOD_LOCKED).',
        );
      }
      if (_isNetworkUnavailable(error)) {
        throw const TaxPeriodRepositoryException(
          'Không có kết nối mạng; chưa thể chốt kỳ thuế.',
        );
      }
      throw TaxPeriodRepositoryException(
        'Không thể chốt kỳ thuế (lỗi máy chủ ${error.response?.statusCode ?? "không xác định"}).',
      );
    }
  }

  @override
  Future<bool> checkReturnDraftAvailable(String periodId) async {
    try {
      final response = await _apiClient
          .get<List<int>>(
            '/tax/periods/${Uri.encodeComponent(periodId)}/return-draft',
            options: Options(responseType: ResponseType.bytes),
          )
          .timeout(_requestTimeout);
      final data = response.data;
      return response.statusCode == 200 && data != null && data.isNotEmpty;
    } on TimeoutException {
      throw const TaxPeriodRepositoryException(
        'Hết thời gian chờ khi kiểm tra tờ khai nháp.',
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return false;
      if (_isNetworkUnavailable(error)) {
        throw const TaxPeriodRepositoryException(
          'Không có kết nối mạng để kiểm tra tờ khai nháp.',
        );
      }
      throw TaxPeriodRepositoryException(
        'Không thể kiểm tra tờ khai nháp (lỗi máy chủ ${error.response?.statusCode ?? "không xác định"}).',
      );
    }
  }

  @override
  Future<List<TaxPeriodResult>> listTaxPeriods() async {
    final response = await _apiClient
        .get<dynamic>('/tax/periods')
        .timeout(_requestTimeout);
    final data = response.data;
    if (data is! Map<String, dynamic> || data['items'] is! List) {
      throw const FormatException('Invalid tax periods response');
    }

    return (data['items'] as List)
        .map((item) {
          if (item is! Map) {
            throw const FormatException('Invalid tax period item');
          }
          return TaxPeriodResult.fromJson(Map<String, dynamic>.from(item));
        })
        .toList(growable: false);
  }

  @override
  Future<TaxPeriodResult> calculateTaxPeriod({
    required String periodId,
    PitMethodApi? pitMethod,
    String? idempotencyKey,
  }) async {
    final key = idempotencyKey?.trim();
    final response = await _apiClient
        .post<dynamic>(
          '/tax/periods/$periodId/calculate',
          data: pitMethod == null ? null : {'pit_method': pitMethod.name},
          options: key == null || key.isEmpty
              ? null
              : Options(headers: {'Idempotency-Key': key}),
        )
        .timeout(_requestTimeout);
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid tax period calculation response');
    }
    return TaxPeriodResult.fromJson(data);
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
  const TaxPeriodRepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

final taxPeriodRepositoryProvider = Provider<TaxPeriodRepository>((ref) {
  return RemoteTaxPeriodRepository(ref.watch(apiClientProvider));
});

final remoteTaxPeriodsProvider = FutureProvider<List<TaxPeriodResult>>((
  ref,
) async {
  return ref.watch(taxPeriodRepositoryProvider).listTaxPeriods();
});
