enum ProductSectorCode {
  goodsDistribution('GOODS_DISTRIBUTION'),
  service('SERVICE'),
  productionTransport('PRODUCTION_TRANSPORT'),
  other('OTHER');

  const ProductSectorCode(this.value);
  final String value;

  static ProductSectorCode parse(Object? value) => values.firstWhere(
    (item) => item.value == value,
    orElse: () => throw const FormatException('Invalid sector_code'),
  );
}

final class ProductRemote {
  const ProductRemote({
    required this.id,
    required this.name,
    required this.unit,
    required this.priceVnd,
    required this.sectorCode,
    required this.version,
    required this.isActive,
    required this.updatedAt,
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
  final int version;
  final bool isActive;
  final DateTime updatedAt;

  factory ProductRemote.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('Product is not an object');
    final json = Map<String, dynamic>.from(value);
    final date = DateTime.tryParse(_requiredString(json, 'updated_at'));
    if (date == null) throw const FormatException('Invalid updated_at');
    return ProductRemote(
      id: _requiredString(json, 'id'),
      sku: _optionalString(json, 'sku'),
      barcode: _optionalString(json, 'barcode'),
      name: _requiredString(json, 'name'),
      unit: _requiredString(json, 'unit'),
      priceVnd: _requiredInt(json, 'price_vnd'),
      sectorCode: ProductSectorCode.parse(json['sector_code']),
      version: _requiredInt(json, 'version'),
      isActive: _requiredBool(json, 'is_active'),
      updatedAt: date.toUtc(),
    );
  }
}

final class ProductPageRemote {
  const ProductPageRemote({required this.items, this.nextCursor});
  final List<ProductRemote> items;
  final String? nextCursor;
  factory ProductPageRemote.fromJson(Object? value) {
    if (value is! Map)
      throw const FormatException('Product page is not an object');
    final json = Map<String, dynamic>.from(value);
    final raw = json['items'];
    if (raw is! List) throw const FormatException('Invalid product items');
    return ProductPageRemote(
      items: raw.map(ProductRemote.fromJson).toList(growable: false),
      nextCursor: json['next_cursor'] as String?,
    );
  }
}

final class InventoryBalanceRemote {
  const InventoryBalanceRemote({
    required this.productId,
    required this.tracked,
    required this.quantity,
  });
  final String productId;
  final bool tracked;
  final int? quantity;
  factory InventoryBalanceRemote.fromJson(Object? value) {
    if (value is! Map)
      throw const FormatException('Inventory is not an object');
    final json = Map<String, dynamic>.from(value);
    return InventoryBalanceRemote(
      productId: _requiredString(json, 'product_id'),
      tracked: _requiredBool(json, 'tracked'),
      quantity: json['quantity'] == null
          ? null
          : _requiredInt(json, 'quantity'),
    );
  }
}

final class InventoryMovementRemote {
  const InventoryMovementRemote({
    required this.id,
    required this.productId,
    required this.movementType,
    required this.quantityDelta,
    required this.balanceAfter,
    required this.referenceId,
    required this.duplicate,
  });
  final String id;
  final String productId;
  final String movementType;
  final int quantityDelta;
  final int balanceAfter;
  final String referenceId;
  final bool duplicate;
  factory InventoryMovementRemote.fromJson(Object? value) {
    if (value is! Map)
      throw const FormatException('Inventory movement is not an object');
    final json = Map<String, dynamic>.from(value);
    return InventoryMovementRemote(
      id: _requiredString(json, 'id'),
      productId: _requiredString(json, 'product_id'),
      movementType: _requiredString(json, 'movement_type'),
      quantityDelta: _requiredInt(json, 'quantity_delta'),
      balanceAfter: _requiredInt(json, 'balance_after'),
      referenceId: _requiredString(json, 'reference_id'),
      duplicate: _requiredBool(json, 'duplicate'),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) throw FormatException('Invalid $key');
  return value;
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('Invalid $key');
  return value;
}

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num || value != value.toInt())
    throw FormatException('Invalid $key');
  return value.toInt();
}

bool _requiredBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! bool) throw FormatException('Invalid $key');
  return value;
}
