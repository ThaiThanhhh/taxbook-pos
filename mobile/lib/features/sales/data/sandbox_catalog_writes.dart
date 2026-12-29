import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:dt13_pos/features/sales/domain/product_form_state.dart';

final class CatalogWriteNeedsReview implements Exception {
  const CatalogWriteNeedsReview();
}

final class SandboxCatalogWrites {
  SandboxCatalogWrites({
    required this.database,
    required this.scope,
    required this.isCurrentSession,
    required this.newId,
    required this.create,
    required this.stockIn,
    required this.stock,
  });

  final AppDatabase database;
  final String scope;
  final bool Function() isCurrentSession;
  final String Function() newId;
  final Future<ProductRemote> Function(
    ProductCreateRequest, {
    required String idempotencyKey,
  })
  create;
  final Future<InventoryMovementRemote> Function({
    required String productId,
    required int quantity,
    required String referenceId,
  })
  stockIn;
  final Future<InventoryBalanceRemote> Function(String) stock;

  void checkSession() {
    if (!isCurrentSession()) throw const CatalogWriteNeedsReview();
  }

  Future<void> _ensure() async {
    checkSession();
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS sandbox_catalog_pending (
        scope TEXT NOT NULL, slot TEXT NOT NULL, request_id TEXT NOT NULL,
        payload TEXT NOT NULL, PRIMARY KEY (scope, slot)
      )
    ''');
  }

  Future<({String key, Map<String, dynamic> payload})?> _read(
    String slot,
  ) async {
    checkSession();
    final row = await database
        .customSelect(
          'SELECT request_id,payload FROM sandbox_catalog_pending WHERE scope=? AND slot=?',
          variables: [Variable(scope), Variable(slot)],
        )
        .getSingleOrNull();
    return row == null
        ? null
        : (
            key: row.read<String>('request_id'),
            payload:
                jsonDecode(row.read<String>('payload')) as Map<String, dynamic>,
          );
  }

  Future<({String key, Map<String, dynamic> payload})> _reserve(
    String slot,
    Map<String, dynamic> payload, {
    String? productId,
  }) async {
    await _ensure();
    return database.transaction(() async {
      final saved = await _read(slot);
      if (saved != null) {
        final comparable = Map.of(saved.payload)..remove('id');
        if (jsonEncode(comparable) != jsonEncode(payload)) {
          throw const CatalogWriteNeedsReview();
        }
        return saved;
      }
      final key = newId();
      final persisted = {...payload, if (productId != null) 'id': productId};
      await database.customStatement(
        'INSERT INTO sandbox_catalog_pending(scope,slot,request_id,payload) VALUES (?,?,?,?)',
        [scope, slot, key, jsonEncode(persisted)],
      );
      return (key: key, payload: persisted);
    });
  }

  Future<void> _ack(String slot, String key) async {
    checkSession();
    await database.customStatement(
      'DELETE FROM sandbox_catalog_pending WHERE scope=? AND slot=? AND request_id=?',
      [scope, slot, key],
    );
  }

  Future<ProductFormRecord?> pendingCreate() async {
    await _ensure();
    final pending = await _read('create');
    if (pending == null) return null;
    final data = pending.payload;
    return ProductFormRecord(
      id: data['id'] as String,
      name: data['name'] as String,
      unitPriceVnd: data['price_vnd'] as int,
      unitLabel: data['unit'] as String,
      isActive: true,
      barcode: data['barcode'] as String?,
    );
  }

  Future<ProductRemote> createFromForm(
    ProductFormRecord form,
    Future<ProductSectorCode> Function() sector,
  ) async {
    await _ensure();
    final pending = await _read('create');
    final payload = <String, dynamic>{
      'name': form.name,
      'unit': form.unitLabel,
      'price_vnd': form.unitPriceVnd,
      'sector_code': pending?.payload['sector_code'] ?? (await sector()).value,
      'barcode': form.barcode,
    };
    final request = await _reserve('create', payload, productId: form.id);
    checkSession();
    final data = request.payload;
    try {
      final result = await create(
        ProductCreateRequest(
          id: data['id'] as String,
          name: data['name'] as String,
          unit: data['unit'] as String,
          priceVnd: data['price_vnd'] as int,
          sectorCode: ProductSectorCode.parse(data['sector_code']),
          barcode: data['barcode'] as String?,
        ),
        idempotencyKey: request.key,
      );
      if (result.id != data['id'])
        throw const FormatException('Product ACK ID mismatch');
      await _ack('create', request.key);
      return result;
    } on ProductApiException catch (error) {
      if (error.kind == ProductApiErrorKind.validation ||
          error.kind == ProductApiErrorKind.duplicateBarcode) {
        await _ack('create', request.key);
      }
      rethrow;
    }
  }

  Future<int?> pendingQuantity(String productId) async {
    await _ensure();
    return (await _read('stock:$productId'))?.payload['quantity'] as int?;
  }

  Future<InventoryBalanceRemote> readStock(String productId) async {
    checkSession();
    final balance = await stock(productId);
    checkSession();
    if (balance.productId != productId)
      throw const FormatException('Stock ID mismatch');
    return balance;
  }

  Future<InventoryBalanceRemote> receive(String productId, int quantity) async {
    if (quantity <= 0 || quantity > 9007199254740991) {
      throw ArgumentError.value(quantity, 'quantity');
    }
    final slot = 'stock:$productId';
    final request = await _reserve(slot, {'quantity': quantity});
    checkSession();
    final movement = await stockIn(
      productId: productId,
      quantity: request.payload['quantity'] as int,
      referenceId: request.key,
    );
    if (movement.productId != productId ||
        movement.referenceId != request.key ||
        movement.quantityDelta != quantity ||
        movement.movementType != 'STOCK_IN') {
      throw const FormatException('Stock-in ACK mismatch');
    }
    final balance = await readStock(productId);
    await _ack(slot, request.key);
    return balance;
  }
}
