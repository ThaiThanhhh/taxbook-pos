import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';

/// Separate read cache: local edits, day stock, order history and outbox are
/// never updated by a Catalog pull.
final class RemoteProductCatalog implements ProductCatalog {
  RemoteProductCatalog({
    required this.database,
    required this.scope,
    required this.isCurrentSession,
    required this.fetch,
  });

  final AppDatabase database;
  final String scope;
  final bool Function() isCurrentSession;
  final Future<ProductPageRemote> Function(String? cursor, DateTime? since)
  fetch;
  Future<List<Product>>? _loading;

  @override
  Future<List<Product>> listForSale() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<List<Product>> _load() async {
    _checkSession();
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS remote_catalog_read (
        scope TEXT NOT NULL, id TEXT NOT NULL, name TEXT NOT NULL,
        unit TEXT NOT NULL, price_vnd INTEGER NOT NULL, active INTEGER NOT NULL,
        version INTEGER NOT NULL, updated_us INTEGER NOT NULL,
        PRIMARY KEY (scope, id)
      )
    ''');
    final arguments = [Variable<String>(scope)];
    final watermark = await database
        .customSelect(
          'SELECT MAX(updated_us) AS watermark FROM remote_catalog_read WHERE scope = ?',
          variables: arguments,
        )
        .getSingle();
    final micros = watermark.readNullable<int>('watermark');
    // The API uses a strict > bound and timestamps can share a millisecond.
    final since = micros == null
        ? null
        : DateTime.fromMicrosecondsSinceEpoch(micros - 1000, isUtc: true);
    try {
      final products = <ProductRemote>[];
      final seen = <String>{};
      String? cursor;
      do {
        _checkSession();
        final page = await fetch(cursor, since);
        _checkSession();
        products.addAll(page.items);
        cursor = page.nextCursor;
        if (cursor != null && (cursor.isEmpty || !seen.add(cursor))) {
          throw const FormatException('Invalid Catalog cursor');
        }
      } while (cursor != null);
      // A failed page must not advance the watermark past an unseen page.
      await database.transaction(() async {
        for (final product in products) {
          _checkSession();
          await database.customStatement(
            '''
            INSERT INTO remote_catalog_read
              (scope,id,name,unit,price_vnd,active,version,updated_us)
            VALUES (?,?,?,?,?,?,?,?)
            ON CONFLICT(scope,id) DO UPDATE SET
              name=excluded.name, unit=excluded.unit, price_vnd=excluded.price_vnd,
              active=excluded.active, version=excluded.version, updated_us=excluded.updated_us
            WHERE excluded.version >= remote_catalog_read.version
          ''',
            [
              scope,
              product.id,
              product.name,
              product.unit,
              product.priceVnd,
              product.isActive ? 1 : 0,
              product.version,
              product.updatedAt.microsecondsSinceEpoch,
            ],
          );
        }
      });
    } on ProductApiException catch (error) {
      if (error.kind != ProductApiErrorKind.offline &&
          error.kind != ProductApiErrorKind.timeout) {
        rethrow;
      }
    }
    _checkSession();
    final rows = await database
        .customSelect(
          'SELECT id,name,unit,price_vnd FROM remote_catalog_read WHERE scope = ? AND active = 1 ORDER BY name,id',
          variables: arguments,
        )
        .get();
    _checkSession();
    return rows
        .map(
          (row) => Product(
            id: row.read<String>('id'),
            name: row.read<String>('name'),
            unitLabel: row.read<String>('unit'),
            unitPriceVnd: row.read<int>('price_vnd'),
          ),
        )
        .toList(growable: false);
  }

  void _checkSession() {
    if (!isCurrentSession()) throw StateError('Catalog session changed');
  }
}
