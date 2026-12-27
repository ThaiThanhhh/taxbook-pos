import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:dt13_pos/features/sales/data/remote_product_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const id = '019414c2-4dae-7abc-8f00-000000000001';
  const secondId = '019414c2-4dae-7abc-8f00-000000000002';
  final updated = DateTime.utc(2026, 12, 26);

  test(
    'full pages, durable incremental bound, inactive and scoped offline read',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      ProductRemote item(String id, {bool active = true, int version = 1}) =>
          ProductRemote(
            id: id,
            name: id,
            unit: 'item',
            priceVnd: 45000,
            sectorCode: ProductSectorCode.goodsDistribution,
            version: version,
            isActive: active,
            updatedAt: updated,
          );
      var mode = 0;
      final calls = <(String?, DateTime?)>[];
      RemoteProductCatalog catalog(String scope) => RemoteProductCatalog(
        database: db,
        scope: scope,
        isCurrentSession: () => true,
        fetch: (cursor, since) async {
          calls.add((cursor, since));
          if (mode == 2)
            throw const ProductApiException(ProductApiErrorKind.offline);
          if (mode == 1)
            return ProductPageRemote(
              items: [item(id, active: false, version: 2)],
            );
          return cursor == null
              ? ProductPageRemote(items: [item(id)], nextCursor: 'next')
              : ProductPageRemote(items: [item(secondId)]);
        },
      );
      expect(
        (await catalog('account:household-a').listForSale()).map((p) => p.id),
        [id, secondId],
      );
      expect(calls, [(null, null), ('next', null)]);
      mode = 1;
      expect(
        (await catalog('account:household-a').listForSale()).single.id,
        secondId,
      );
      expect(calls.last.$2, updated.subtract(const Duration(milliseconds: 1)));
      mode = 2;
      expect(
        (await catalog('account:household-a').listForSale()).single.id,
        secondId,
      );
      expect(await catalog('account:household-b').listForSale(), isEmpty);
      expect(await catalog('other-account:household-a').listForSale(), isEmpty);
    },
  );

  test(
    'v3 fixture preserves pending data when catalog cache opens on the current schema',
    () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (db) {
            db.execute(
              "CREATE TABLE orders (id TEXT PRIMARY KEY, invoice_code TEXT)",
            );
            db.execute(
              "INSERT INTO orders VALUES ('order-pending', 'existing-code')",
            );
            db.execute("CREATE TABLE outbox (id TEXT PRIMARY KEY, state TEXT)");
            db.execute("INSERT INTO outbox VALUES ('operation', 'PENDING')");
            db.execute('PRAGMA user_version = 3');
          },
        ),
      );
      addTearDown(db.close);
      final catalog = RemoteProductCatalog(
        database: db,
        scope: 'fixture',
        isCurrentSession: () => true,
        fetch: (_, _) async => const ProductPageRemote(items: []),
      );
      expect(await catalog.listForSale(), isEmpty);
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle())
            .data
            .values
            .single,
        db.schemaVersion,
      );
      final order = await db.customSelect('SELECT * FROM orders').getSingle();
      expect(order.read<String>('invoice_code'), 'existing-code');
      expect(
        order.data.keys,
        containsAll(['cancelled_at', 'cancel_reason', 'cancel_note']),
      );
      expect(
        (await db.customSelect('SELECT state FROM outbox').getSingle())
            .read<String>('state'),
        'PENDING',
      );
      expect(
        await db.customSelect('SELECT * FROM bank_match_outbox').get(),
        isEmpty,
      );
    },
  );
}
