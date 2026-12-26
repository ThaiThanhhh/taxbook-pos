import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '019ab000-0000-7000-8000-000000000001';

  test('parses product and inventory contracts', () {
    final product = ProductRemote.fromJson({
      'id': id,
      'name': 'Cơm',
      'unit': 'phần',
      'price_vnd': 45000,
      'sector_code': 'GOODS_DISTRIBUTION',
      'version': 1,
      'is_active': true,
      'updated_at': '2026-12-24T00:00:00.000Z',
    });
    expect(product.id, id);
    expect(product.priceVnd, 45000);
    expect(
      InventoryBalanceRemote.fromJson({
        'product_id': id,
        'tracked': true,
        'quantity': 100,
      }).quantity,
      100,
    );
    expect(
      InventoryMovementRemote.fromJson({
        'id': id,
        'product_id': id,
        'movement_type': 'STOCK_IN',
        'quantity_delta': 100,
        'balance_after': 100,
        'reference_id': id,
        'duplicate': false,
      }).movementType,
      'STOCK_IN',
    );
  });

  test('request validates stable UUID and idempotency key', () {
    final request = ProductCreateRequest(
      id: id,
      name: 'Cơm',
      unit: 'phần',
      priceVnd: 45000,
      sectorCode: ProductSectorCode.goodsDistribution,
    );
    expect(request.toJson()['id'], id);
    expect(
      () => ProductCreateRequest(
        id: 'not-a-uuid',
        name: 'Cơm',
        unit: 'phần',
        priceVnd: 45000,
        sectorCode: ProductSectorCode.goodsDistribution,
      ).toJson(),
      throwsFormatException,
    );
  });
}
