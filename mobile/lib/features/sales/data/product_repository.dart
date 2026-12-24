import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/features/sales/data/drift_day_stock_store.dart';
import 'package:dt13_pos/features/sales/domain/day_stock.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:flutter/services.dart';

/// Kho sản phẩm local. Chỉ lớp data biết Flutter asset và drift.
final class ProductRepository implements ProductCatalog {
  ProductRepository({
    required this._database,
    required this._clock,
    DayStockStore? dayStock,
    AssetBundle? assetBundle,
  }) : _dayStock = dayStock ?? DriftDayStockStore(_database),
       _assetBundle = assetBundle ?? rootBundle;

  static const String comTamAssetPath = 'assets/seed/com_tam.json';

  final AppDatabase _database;
  final Clock _clock;
  final DayStockStore _dayStock;
  final AssetBundle _assetBundle;
  Future<void>? _barcodesReady;

  /// Bảng mã vạch local, không thuộc schema drift (F01 không có cột barcode).
  /// Không đụng API sync/outbox. UNIQUE cho phép nhiều NULL, không cho trùng mã.
  Future<void> _ensureBarcodes() {
    return _barcodesReady ??= _database.customStatement(
      'CREATE TABLE IF NOT EXISTS product_barcodes ('
      'product_id TEXT NOT NULL PRIMARY KEY, '
      'barcode TEXT NOT NULL UNIQUE)',
    );
  }

  Future<void>? _imagesReady;

  /// Bảng ảnh món local (imageKey = đường dẫn tệp trong thư mục app).
  Future<void> _ensureImages() {
    return _imagesReady ??= _database.customStatement(
      'CREATE TABLE IF NOT EXISTS product_images ('
      'product_id TEXT NOT NULL PRIMARY KEY, '
      'image_key TEXT NOT NULL)',
    );
  }

  /// imageKey của món. Null khi chưa có ảnh thật.
  Future<String?> imageKeyOf(String id) async {
    await _ensureImages();
    final row = await _database
        .customSelect(
          'SELECT image_key FROM product_images WHERE product_id = ?',
          variables: [Variable<String>(id)],
        )
        .getSingleOrNull();
    return row?.read<String>('image_key');
  }

  /// Gán ảnh thật cho món (ghi đè nếu có). [imageKey] rỗng → xóa ảnh.
  Future<void> setImage(String id, String? imageKey) async {
    await _ensureImages();
    final key = imageKey?.trim() ?? '';
    if (key.isEmpty) {
      await _database.customStatement(
        'DELETE FROM product_images WHERE product_id = ?',
        [Variable<String>(id)],
      );
      return;
    }
    await _database.customStatement(
      'INSERT INTO product_images (product_id, image_key) VALUES (?, ?) '
      'ON CONFLICT(product_id) DO UPDATE SET image_key = excluded.image_key',
      [Variable<String>(id), Variable<String>(key)],
    );
  }

  /// Đọc cả món đã ẩn, để màn sửa nạp lại được.
  Future<StoredProductForm?> readProductForm(String id) async {
    await _ensureBarcodes();
    final row = await (_database.select(
      _database.products,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final code = await _database
        .customSelect(
          'SELECT barcode FROM product_barcodes WHERE product_id = ?',
          variables: [Variable<String>(id)],
        )
        .getSingleOrNull();
    final image = await imageKeyOf(id);
    return StoredProductForm(
      id: row.id,
      name: row.name,
      unitPriceVnd: row.unitPriceVnd,
      unitLabel: row.unitLabel,
      isActive: row.isActive == 1,
      barcode: code?.read<String>('barcode'),
      imageKey: image,
    );
  }

  /// Chủ mã vạch, kể cả món đã ẩn. Null nếu chưa ai dùng.
  Future<({String id, String name})?> barcodeOwner(String barcode) async {
    await _ensureBarcodes();
    final code = barcode.trim();
    if (code.isEmpty) return null;
    final row = await _database
        .customSelect(
          'SELECT p.id AS id, p.name AS name '
          'FROM product_barcodes b '
          'INNER JOIN products p ON p.id = b.product_id '
          'WHERE b.barcode = ?',
          variables: [Variable<String>(code)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (id: row.read<String>('id'), name: row.read<String>('name'));
  }

  /// Ghi món + mã vạch + ảnh trong một transaction. Không gọi mạng.
  ///
  /// Trùng mã của sản phẩm khác thì ném [ProductBarcodeTaken], không ghi dở.
  /// [imageKey] null/empty = giữ nguyên ảnh cũ; [clearImage] = xoá ảnh.
  Future<void> writeProduct({
    required String id,
    required String name,
    required int unitPriceVnd,
    required String unitLabel,
    required bool isActive,
    String? barcode,
    String? imageKey,
    bool clearImage = false,
  }) async {
    await _ensureBarcodes();
    await _ensureImages();
    final trimmedName = name.trim();
    final code = barcode?.trim();
    final stored = (code == null || code.isEmpty) ? null : code;
    final updatedAt = _clock.nowUtc().toUtc().toIso8601String();
    await _database.transaction(() async {
      if (stored != null) {
        final owner = await _database
            .customSelect(
              'SELECT p.id AS id, p.name AS name '
              'FROM product_barcodes b '
              'INNER JOIN products p ON p.id = b.product_id '
              'WHERE b.barcode = ?',
              variables: [Variable<String>(stored)],
            )
            .getSingleOrNull();
        if (owner != null && owner.read<String>('id') != id) {
          throw ProductBarcodeTaken(owner.read<String>('name'));
        }
      }
      await _database
          .into(_database.products)
          .insertOnConflictUpdate(
            ProductsCompanion.insert(
              id: id,
              name: trimmedName,
              unitPriceVnd: unitPriceVnd,
              unitLabel: unitLabel,
              isActive: Value(isActive ? 1 : 0),
              updatedAt: updatedAt,
            ),
          );
      await _database.customStatement(
        'DELETE FROM product_barcodes WHERE product_id = ?',
        [id],
      );
      if (stored != null) {
        await _database.customStatement(
          'INSERT INTO product_barcodes (product_id, barcode) VALUES (?, ?)',
          [id, stored],
        );
      }
      if (clearImage) {
        await _database.customStatement(
          'DELETE FROM product_images WHERE product_id = ?',
          [id],
        );
      } else if (imageKey != null && imageKey.trim().isNotEmpty) {
        await _database.customStatement(
          'INSERT INTO product_images (product_id, image_key) VALUES (?, ?) '
          'ON CONFLICT(product_id) DO UPDATE SET image_key = excluded.image_key',
          [id, imageKey.trim()],
        );
      }
    });
  }

  /// Xóa món khỏi bảng products và các bảng phụ (mã vạch, ảnh, tồn theo
  /// ngày). Đơn đã bán giữ nguyên tên và giá lúc bán (order_items chỉ lưu
  /// product_id dạng text, không khóa ngoại).
  Future<void> deleteProduct(String id) async {
    await _database.transaction(() async {
      await _ensureBarcodes();
      await _database.customStatement(
        'DELETE FROM product_barcodes WHERE product_id = ?',
        [id],
      );
      await _ensureImages();
      await _database.customStatement(
        'DELETE FROM product_images WHERE product_id = ?',
        [id],
      );
      await _dayStock.removeProduct(id);
      final changed =
          await (_database.delete(
            _database.products,
          )..where((p) => p.id.equals(id))).go();
      if (changed == 0) {
        throw StateError('Không thấy sản phẩm để xóa.');
      }
    });
  }

  /// Đọc, kiểm tra toàn bộ asset trước khi bắt đầu transaction.
  ///
  /// Id giữ nguyên từ JSON. Upsert theo khóa chính nên gọi lại không nhân đôi;
  /// không xóa các sản phẩm khác trong DB. Mọi lỗi được truyền cho người gọi.
  Future<void> seedFromAsset({String assetPath = comTamAssetPath}) async {
    final source = await _assetBundle.loadString(assetPath);
    final Object? decoded = jsonDecode(source);
    final updatedAt = _clock.nowUtc().toUtc().toIso8601String();
    final rows = _parseProducts(decoded, updatedAt: updatedAt);

    // Chỉ await thao tác DB trong transaction, không đọc asset hay gọi Clock.
    await _database.transaction(() async {
      await _database.batch((batch) {
        batch.insertAllOnConflictUpdate(_database.products, rows);
      });
    });
  }

  /// Có món nào trong bảng chưa (kể cả món đã tắt).
  Future<bool> hasAnyProduct() async {
    final row =
        await (_database.selectOnly(_database.products)
              ..addColumns([_database.products.id])
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// Món đang bán (`is_active = 1`), theo thứ tự nạp vào DB (rowid). Upsert
  /// giữ nguyên rowid nên seed lại không xáo thứ tự lưới.
  ///
  /// Gắn tồn hôm nay (VN) nếu đã nhập đầu ngày.
  @override
  Future<List<Product>> listForSale() async {
    final query = _database.select(_database.products)
      ..where((p) => p.isActive.equals(1))
      ..orderBy([(p) => OrderingTerm.asc(p.rowId)]);
    final rows = await query.get();
    final stock = await _dayStock.loadDay(vnDayKey(_clock.nowUtc()));
    await _ensureImages();
    final imageRows = await _database.customSelect(
      'SELECT product_id, image_key FROM product_images',
    ).get();
    final images = <String, String>{
      for (final row in imageRows)
        row.read<String>('product_id'): row.read<String>('image_key'),
    };
    return [
      for (final row in rows)
        Product(
          id: row.id,
          name: row.name,
          unitPriceVnd: row.unitPriceVnd,
          unitLabel: row.unitLabel,
          imageKey: images[row.id],
          stockOpening: stock[row.id]?.openingQty,
          stockRemaining: stock[row.id]?.remainingQty,
        ),
    ];
  }

  /// Tồn theo ngày — dùng màn nhập đầu ngày / trừ sau bán.
  DayStockStore get dayStock => _dayStock;
}

List<ProductsCompanion> _parseProducts(
  Object? decoded, {
  required String updatedAt,
}) {
  if (decoded is! List<Object?> || decoded.isEmpty) {
    throw const FormatException('Danh sách món phải là một mảng không rỗng.');
  }

  final ids = <String>{};
  final rows = <ProductsCompanion>[];
  for (var index = 0; index < decoded.length; index++) {
    final item = decoded[index];
    if (item is! Map<String, Object?>) {
      throw FormatException('Món ở dòng ${index + 1} phải là một đối tượng.');
    }

    final id = _requiredString(item, 'id', index);
    final name = _requiredString(item, 'name', index);
    final unitLabel = _requiredString(item, 'unit_label', index);
    final price = item['unit_price_vnd'];
    if (price is! int || price < 1) {
      throw FormatException(
        'Giá món ở dòng ${index + 1} phải là số nguyên lớn hơn 0.',
      );
    }
    if (!ids.add(id)) {
      throw FormatException('Mã món bị trùng ở dòng ${index + 1}.');
    }

    rows.add(
      ProductsCompanion.insert(
        id: id,
        name: name,
        unitPriceVnd: price,
        unitLabel: unitLabel,
        isActive: const Value(1),
        updatedAt: updatedAt,
      ),
    );
  }
  return rows;
}

String _requiredString(Map<String, Object?> item, String field, int index) {
  final value = item[field];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException(
      'Trường $field ở dòng ${index + 1} phải là chuỗi không rỗng.',
    );
  }
  return value;
}

/// Món đọc cho form sửa, gồm cả món đã ẩn, mã vạch và ảnh (nếu có).
final class StoredProductForm {
  const StoredProductForm({
    required this.id,
    required this.name,
    required this.unitPriceVnd,
    required this.unitLabel,
    required this.isActive,
    this.barcode,
    this.imageKey,
  });

  final String id;
  final String name;
  final int unitPriceVnd;
  final String unitLabel;
  final bool isActive;
  final String? barcode;

  /// Đường dẫn tệp ảnh thật của món. Null = chưa có.
  final String? imageKey;
}

/// Mã vạch đã thuộc sản phẩm khác. Transaction được rollback.
final class ProductBarcodeTaken implements Exception {
  const ProductBarcodeTaken(this.ownerName);

  final String ownerName;

  @override
  String toString() => 'ProductBarcodeTaken($ownerName)';
}
