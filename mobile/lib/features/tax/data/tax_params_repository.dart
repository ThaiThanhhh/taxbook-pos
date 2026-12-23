import 'dart:async';

import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/tax/domain/tax_params.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract class TaxParamsRepository {
  Future<TaxParams> getTaxParams();
}

class RemoteTaxParamsRepository implements TaxParamsRepository {
  const RemoteTaxParamsRepository(this._apiClient);

  final ApiClient _apiClient;

  static const Duration _requestTimeout = Duration(seconds: 3);

  @override
  Future<TaxParams> getTaxParams() async {
    try {
      final response = await _apiClient
          .get<Map<String, dynamic>>('/tax/params')
          .timeout(_requestTimeout);
      final data = response.data;
      if (data == null) {
        return TaxParams.offlineFallback;
      }
      return TaxParams.fromJson(data, isOfflineFallback: false);
    } on Exception {
      // Mất mạng hoặc backend chưa phản hồi -> dùng tham số cục bộ & gắn nhãn ước tính offline (ADR-013)
      return TaxParams.offlineFallback;
    }
  }
}

final taxParamsRepositoryProvider = Provider<TaxParamsRepository>((ref) {
  return RemoteTaxParamsRepository(ref.watch(apiClientProvider));
});

final taxParamsProvider = FutureProvider<TaxParams>((ref) {
  return ref.watch(taxParamsRepositoryProvider).getTaxParams();
});
