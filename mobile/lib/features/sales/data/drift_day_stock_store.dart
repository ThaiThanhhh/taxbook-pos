import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/features/sales/domain/day_stock.dart';

/// Tồn theo ngày trên SQLite side-table (giống product_barcodes — ngoài schema drift F01).
final class DriftDayStockStore implements DayStockStore {
  DriftDayStockStore(this._db);

  final AppDatabase _db;
  Future<void>? _ready;

  Future<void> _ensure() {
    return _ready ??= _db.customStatement(
      'CREATE TABLE IF NOT EXISTS product_day_stock ('
      'product_id TEXT NOT NULL, '
      'day_key TEXT NOT NULL, '
      'opening_qty INTEGER NOT NULL, '
      'remaining_qty INTEGER NOT NULL, '
      'PRIMARY KEY (product_id, day_key)'
      ')',
    );
  }

  @override
  Future<Map<String, DayStockEntry>> loadDay(String dayKey) async {
    await _ensure();
    final rows = await _db
        .customSelect(
          'SELECT product_id, opening_qty, remaining_qty '
          'FROM product_day_stock WHERE day_key = ?',
          variables: [Variable<String>(dayKey)],
        )
        .get();
    return {
      for (final row in rows)
        row.read<String>('product_id'): DayStockEntry(
          productId: row.read<String>('product_id'),
          openingQty: row.read<int>('opening_qty'),
          remainingQty: row.read<int>('remaining_qty'),
        ),
    };
  }

  @override
  Future<void> setOpenings({
    required String dayKey,
    required Map<String, int> openings,
  }) async {
    await _ensure();
    await _db.transaction(() async {
      for (final entry in openings.entries) {
        final qty = entry.value < 0 ? 0 : entry.value;
        await _db.customStatement(
          'INSERT INTO product_day_stock '
          '(product_id, day_key, opening_qty, remaining_qty) '
          'VALUES (?, ?, ?, ?) '
          'ON CONFLICT(product_id, day_key) DO UPDATE SET '
          'opening_qty = excluded.opening_qty, '
          'remaining_qty = excluded.remaining_qty',
          [entry.key, dayKey, qty, qty],
        );
      }
    });
  }

  @override
  Future<void> consume({
    required String dayKey,
    required Map<String, int> quantities,
  }) async {
    if (quantities.isEmpty) return;
    await _ensure();
    await _db.transaction(() async {
      for (final entry in quantities.entries) {
        final qty = entry.value;
        if (qty <= 0) continue;
        await _db.customStatement(
          'UPDATE product_day_stock '
          'SET remaining_qty = MAX(0, remaining_qty - ?) '
          'WHERE product_id = ? AND day_key = ?',
          [qty, entry.key, dayKey],
        );
      }
    });
  }

  @override
  Future<void> removeProduct(String productId) async {
    await _ensure();
    await _db.customStatement(
      'DELETE FROM product_day_stock WHERE product_id = ?',
      [productId],
    );
  }
}
