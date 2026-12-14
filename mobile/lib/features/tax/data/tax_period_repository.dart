import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract class TaxPeriodRepository {
  Future<List<TaxPeriodResult>> listTaxPeriods();

  Future<TaxPeriodResult> calculateTaxPeriod({
    required String periodId,
    PitMethodApi? pitMethod,
    String? idempotencyKey,
  });
}

class RemoteTaxPeriodRepository implements TaxPeriodRepository {
  const RemoteTaxPeriodRepository(this._apiClient);

  final ApiClient _apiClient;

  @override
  Future<List<TaxPeriodResult>> listTaxPeriods() async {
    final response = await _apiClient.get<dynamic>('/tax/periods');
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
    final response = await _apiClient.post<dynamic>(
      '/tax/periods/$periodId/calculate',
      data: pitMethod == null ? null : {'pit_method': pitMethod.name},
      options: key == null || key.isEmpty
          ? null
          : Options(headers: {'Idempotency-Key': key}),
    );
    final data = response.data;
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Invalid tax period calculation response');
    }
    return TaxPeriodResult.fromJson(data);
  }
}

final taxPeriodRepositoryProvider = Provider<TaxPeriodRepository>((ref) {
  return RemoteTaxPeriodRepository(ref.watch(apiClientProvider));
});

final remoteTaxPeriodsProvider = FutureProvider<List<TaxPeriodResult>>((
  ref,
) async {
  try {
    return await ref.watch(taxPeriodRepositoryProvider).listTaxPeriods();
  } on DioException {
    return const [];
  }
});
