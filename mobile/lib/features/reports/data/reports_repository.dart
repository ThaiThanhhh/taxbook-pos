import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/features/reports/domain/cashflow_day.dart';
import 'package:dt13_pos/features/reports/domain/daily_profit.dart';
import 'package:dt13_pos/features/reports/domain/top_product.dart';
import 'package:intl/intl.dart';

/// Báo hiệu máy chủ chưa cài endpoint báo cáo dòng tiền (`404 Not Found`).
class CashflowEndpointUnavailableException implements Exception {
  const CashflowEndpointUnavailableException();

  @override
  String toString() => 'Báo cáo dòng tiền chưa sẵn sàng trên máy chủ.';
}

class ReportsRepository {
  ReportsRepository(this._api);

  final ApiClient _api;

  static final DateFormat _apiDate = DateFormat('yyyy-MM-dd');
  static const Duration _requestTimeout = Duration(seconds: 3);

  Future<DailyProfit> getDailyProfit(DateTime date) async {
    final response = await _api
        .get<Map<String, dynamic>>(
          '/reports/daily-profit',
          queryParameters: {'date': _apiDate.format(date)},
        )
        .timeout(_requestTimeout);
    final data = response.data;
    if (data == null) {
      throw const FormatException('Máy chủ trả về dữ liệu rỗng');
    }
    return DailyProfit.fromJson(data);
  }

  /// Hợp đồng: from/to bắt buộc, limit 1..50 (mặc định 10),
  /// phản hồi dạng `{ "items": [...] }`.
  Future<List<TopProduct>> getTopProducts({
    required DateTime from,
    required DateTime to,
    int limit = 10,
  }) async {
    final response = await _api
        .get<Map<String, dynamic>>(
          '/reports/top-products',
          queryParameters: {
            'from': _apiDate.format(from),
            'to': _apiDate.format(to),
            'limit': limit,
          },
        )
        .timeout(_requestTimeout);
    final data = response.data;
    if (data == null) {
      throw const FormatException('Máy chủ trả về dữ liệu rỗng');
    }
    final items = data['items'] as List<dynamic>;
    return items
        .map((e) => TopProduct.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Hợp đồng OpenAPI (`GET /reports/cashflow`):
  /// from/to bắt buộc (`YYYY-MM-DD`), phản hồi dạng `{ "items": [CashflowDay] }`.
  Future<List<CashflowDay>> getCashflow({
    required DateTime from,
    required DateTime to,
  }) async {
    try {
      final response = await _api
          .get<Map<String, dynamic>>(
            '/reports/cashflow',
            queryParameters: {
              'from': _apiDate.format(from),
              'to': _apiDate.format(to),
            },
          )
          .timeout(_requestTimeout);
      final data = response.data;
      if (data == null) {
        throw const FormatException('Máy chủ trả về dữ liệu rỗng');
      }
      final items = data['items'];
      if (items is! List<dynamic>) {
        throw const FormatException('Danh sách dòng tiền không hợp lệ');
      }
      return items.map((e) {
        if (e is! Map<String, dynamic>) {
          throw const FormatException('Phần tử dòng tiền không hợp lệ');
        }
        return CashflowDay.fromJson(e);
      }).toList();
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        throw const CashflowEndpointUnavailableException();
      }
      rethrow;
    }
  }
}
