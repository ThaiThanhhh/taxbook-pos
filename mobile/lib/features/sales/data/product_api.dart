import 'package:dio/dio.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/auth_interceptor.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';

enum ProductApiErrorKind {
  timeout,
  offline,
  unauthorized,
  forbidden,
  notFound,
  validation,
  conflict,
  duplicateBarcode,
  idempotencyConflict,
  malformed,
  server,
  unknown,
}

final class ProductApiException implements Exception {
  const ProductApiException(this.kind, {this.statusCode});
  final ProductApiErrorKind kind;
  final int? statusCode;
  @override
  String toString() => 'ProductApiException($kind, $statusCode)';
}

final class ProductCreateRequest {
  const ProductCreateRequest({
    required this.id,
    required this.name,
    required this.unit,
    required this.priceVnd,
    required this.sectorCode,
    this.sku,
    this.barcode,
  });
  final String id;
  final String? sku;
  final String? barcode;
  final String name;
  final String unit;
  final int priceVnd;
  final ProductSectorCode sectorCode;
  Map<String, dynamic> toJson() => {
    'id': _uuid(id),
    if (sku != null) 'sku': sku,
    if (barcode != null) 'barcode': barcode,
    'name': name,
    'unit': unit,
    'price_vnd': priceVnd,
    'sector_code': sectorCode.value,
  };
}

final class ProductUpdateRequest {
  const ProductUpdateRequest({
    required this.version,
    required this.name,
    required this.unit,
    required this.priceVnd,
    required this.sectorCode,
    this.sku,
    this.barcode,
    this.isActive,
  });
  final String? sku;
  final String? barcode;
  final String name;
  final String unit;
  final int priceVnd;
  final ProductSectorCode sectorCode;
  final int version;
  final bool? isActive;
  Map<String, dynamic> toJson() => {
    if (sku != null) 'sku': sku,
    if (barcode != null) 'barcode': barcode,
    'name': name,
    'unit': unit,
    'price_vnd': priceVnd,
    'sector_code': sectorCode.value,
    'version': version,
    if (isActive != null) 'is_active': isActive,
  };
}

final class ProductApi {
  const ProductApi(this._client);
  final ApiClient _client;

  Future<ProductPageRemote> list({
    int? limit,
    String? cursor,
    DateTime? updatedSince,
  }) async {
    final response = await _request(
      () => _client.get<Object?>(
        '/products',
        queryParameters: {
          if (limit != null) 'limit': limit,
          if (cursor != null) 'cursor': cursor,
          if (updatedSince != null)
            'updated_since': updatedSince.toUtc().toIso8601String(),
        },
      ),
    );
    return ProductPageRemote.fromJson(response.data);
  }

  Future<ProductRemote> create(
    ProductCreateRequest request, {
    required String idempotencyKey,
  }) async {
    final response = await _request(
      () => _client.post<Object?>(
        '/products',
        data: request.toJson(),
        options: _options(idempotencyKey),
      ),
    );
    return ProductRemote.fromJson(response.data);
  }

  Future<ProductRemote> update(String id, ProductUpdateRequest request) async {
    final response = await _request(
      () => _client.put<Object?>(
        '/products/${Uri.encodeComponent(id)}',
        data: request.toJson(),
      ),
    );
    return ProductRemote.fromJson(response.data);
  }

  Future<ProductRemote> byBarcode(String barcode) async {
    final response = await _request(
      () => _client.get<Object?>(
        '/products/by-barcode/${Uri.encodeComponent(barcode)}',
      ),
    );
    return ProductRemote.fromJson(response.data);
  }

  Future<InventoryBalanceRemote> stock(String productId) async {
    final response = await _request(
      () => _client.get<Object?>(
        '/products/${Uri.encodeComponent(productId)}/stock',
      ),
    );
    return InventoryBalanceRemote.fromJson(response.data);
  }

  Future<InventoryMovementRemote> stockIn({
    required String productId,
    required int quantity,
    required String referenceId,
  }) async {
    final response = await _request(
      () => _client.post<Object?>(
        '/products/${Uri.encodeComponent(productId)}/stock-in',
        data: {'quantity': quantity, 'reference_id': _uuid(referenceId)},
        options: _options(referenceId),
      ),
    );
    return InventoryMovementRemote.fromJson(response.data);
  }

  Options _options(String key) => Options(
    headers: {'Idempotency-Key': _uuid(key)},
    extra: {AuthInterceptor.safeReplayKey: true},
  );
  Future<Response<Object?>> _request(
    Future<Response<Object?>> Function() request,
  ) async {
    try {
      return await request();
    } on FormatException {
      throw const ProductApiException(ProductApiErrorKind.malformed);
    } on DioException catch (error) {
      throw ProductApiException(
        _map(error),
        statusCode: error.response?.statusCode,
      );
    }
  }

  ProductApiErrorKind _map(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return ProductApiErrorKind.timeout;
      case DioExceptionType.connectionError:
        return ProductApiErrorKind.offline;
      default:
        final status = error.response?.statusCode;
        if (status == 401) return ProductApiErrorKind.unauthorized;
        if (status == 403) return ProductApiErrorKind.forbidden;
        if (status == 404) return ProductApiErrorKind.notFound;
        if (status == 422) return ProductApiErrorKind.validation;
        if (status == 409) {
          final body = error.response?.data;
          final message = body is Map
              ? '${body['message'] ?? ''}'.toLowerCase()
              : '';
          if (message.contains('vạch'))
            return ProductApiErrorKind.duplicateBarcode;
          if (message.contains('idempotency'))
            return ProductApiErrorKind.idempotencyConflict;
          return ProductApiErrorKind.conflict;
        }
        if (status != null && status >= 500) return ProductApiErrorKind.server;
        return ProductApiErrorKind.unknown;
    }
  }
}

String _uuid(String value) {
  final normalized = value.trim().toLowerCase();
  if (!RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  ).hasMatch(normalized))
    throw const FormatException('Expected UUID');
  return normalized;
}
