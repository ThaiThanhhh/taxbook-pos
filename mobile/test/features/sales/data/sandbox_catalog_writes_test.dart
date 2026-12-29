import 'dart:io';

import 'package:drift/native.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes.dart';
import 'package:dt13_pos/features/sales/data/sandbox_product_form_store.dart';
import 'package:dt13_pos/features/sales/domain/product_form_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

const sector = ProductSectorCode.goodsDistribution;
const timeout = ProductApiException(ProductApiErrorKind.timeout);
const uuid = Uuid();

ProductFormRecord form(String id, {String name = 'Cơm 6A.2'}) =>
    ProductFormRecord(
      id: id,
      name: name,
      unitPriceVnd: 45000,
      unitLabel: 'phần',
      isActive: true,
    );

void main() {
  test(
    'keeps original create and stock-in requests after lost ACK and restart',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final id = uuid.v7();
      final calls = <(String, String, String)>[];
      final references = <String>[];
      var current = true;
      var loss = true;
      SandboxCatalogWrites service(String scope) => SandboxCatalogWrites(
        database: db,
        scope: scope,
        isCurrentSession: () => current,
        newId: uuid.v7,
        create: (request, {required idempotencyKey}) async {
          calls.add((request.id, idempotencyKey, request.name));
          if (loss) throw timeout;
          return ProductRemote(
            id: request.id,
            name: request.name,
            unit: request.unit,
            priceVnd: request.priceVnd,
            sectorCode: sector,
            version: 1,
            isActive: true,
            updatedAt: DateTime.utc(2026),
          );
        },
        stockIn:
            ({
              required productId,
              required quantity,
              required referenceId,
            }) async {
              references.add(referenceId);
              if (loss) throw timeout;
              return InventoryMovementRemote(
                id: 'movement',
                productId: productId,
                movementType: 'STOCK_IN',
                quantityDelta: quantity,
                balanceAfter: 100,
                referenceId: referenceId,
                duplicate: true,
              );
            },
        stock: (id) async =>
            InventoryBalanceRemote(productId: id, tracked: true, quantity: 100),
      );
      await expectLater(
        service('one').createFromForm(form(id), () async => sector),
        throwsA(timeout),
      );
      await expectLater(service('one').receive(id, 100), throwsA(timeout));
      expect(await service('two').pendingCreate(), isNull);
      expect(await service('two').pendingQuantity(id), isNull);
      expect(await service('one').pendingQuantity(id), 100);
      expect((await service('one').pendingCreate())?.id, id);
      await expectLater(
        service('one').receive(id, 101),
        throwsA(isA<CatalogWriteNeedsReview>()),
      );
      await expectLater(
        service(
          'one',
        ).createFromForm(form(id, name: 'Changed'), () async => sector),
        throwsA(isA<CatalogWriteNeedsReview>()),
      );
      current = false;
      await expectLater(
        service('one').receive(id, 100),
        throwsA(isA<CatalogWriteNeedsReview>()),
      );
      current = true;
      loss = false;
      expect(
        (await service('one').createFromForm(
          form(uuid.v7()),
          () async => throw StateError('not needed'),
        )).id,
        id,
      );
      expect(calls, [calls.first, calls.first]);
      expect((await service('one').receive(id, 100)).quantity, 100);
      expect(references, [references.first, references.first]);
      expect(await service('one').pendingCreate(), isNull);
      expect(await service('one').pendingQuantity(id), isNull);
    },
  );

  if (Platform.environment['TAXBOOK_6A2_HTTP_SMOKE'] == '1') {
    test(
      'Dio to PostgreSQL sandbox: create, conflict, inactive, stock and roles',
      () async {
        Future<ProductApi> api(String key) async {
          final storage = InMemoryTokenStorage();
          await storage.saveAccessToken(Platform.environment[key]!);
          final client = ApiClient(
            env: const AppEnv(
              flavor: Flavor.dev,
              apiBaseUrl: 'http://127.0.0.1:3098/api/v1',
              enableHttpLog: false,
            ),
            tokenStorage: storage,
          );
          addTearDown(client.dio.close);
          return ProductApi(client);
        }

        final owner = await api('TAXBOOK_6A2_OWNER');
        final admin = await api('TAXBOOK_6A2_ADMIN');
        final accountant = await api('TAXBOOK_6A2_ACCOUNTANT');
        final outsider = await api('TAXBOOK_6A2_OUTSIDER');
        final dir = await Directory.systemTemp.createTemp(
          'taxbook_catalog_test_',
        );
        final file = File('${dir.path}/fixture.sqlite');
        var db = AppDatabase(NativeDatabase(file));
        addTearDown(() => db.close());
        var dropCreateAck = true;
        var dropStockAck = true;
        SandboxCatalogWrites service() => SandboxCatalogWrites(
          database: db,
          scope: 'isolated-http-fixture',
          isCurrentSession: () => true,
          newId: uuid.v7,
          create: (input, {required idempotencyKey}) async {
            final value = await owner.create(
              input,
              idempotencyKey: idempotencyKey,
            );
            if (dropCreateAck) {
              dropCreateAck = false;
              throw timeout;
            }
            return value;
          },
          stockIn:
              ({
                required productId,
                required quantity,
                required referenceId,
              }) async {
                final value = await admin.stockIn(
                  productId: productId,
                  quantity: quantity,
                  referenceId: referenceId,
                );
                if (dropStockAck) {
                  dropStockAck = false;
                  throw timeout;
                }
                expect(value.duplicate, isTrue);
                return value;
              },
          stock: owner.stock,
        );
        final id = Platform.environment['TAXBOOK_6A2_PRODUCT_ID']!;
        final initial = form(id);
        await expectLater(
          service().createFromForm(initial, () async => sector),
          throwsA(timeout),
        );
        await db.close();
        db = AppDatabase(NativeDatabase(file));
        expect((await service().pendingCreate())?.id, id);
        expect(
          (await service().createFromForm(initial, () async => sector)).id,
          id,
        );
        expect((await owner.list()).items.where((p) => p.id == id).length, 1);
        final noStock = await owner.stock(id);
        expect(noStock.tracked, isFalse);
        expect(noStock.quantity, isNull);
        final editor = SandboxProductFormStore(
          owner,
          service(),
          () async => sector,
        );
        final stale = SandboxProductFormStore(
          owner,
          service(),
          () async => sector,
        );
        await editor.load(id);
        await stale.load(id);
        await editor.save(form(id, name: 'Cơm 6A.2 updated'));
        await expectLater(
          stale.save(form(id)),
          throwsA(isA<CatalogWriteNeedsReview>()),
        );
        await expectLater(
          stale.save(form(id)),
          throwsA(isA<CatalogWriteNeedsReview>()),
        );
        expect((await stale.load(id))?.name, 'Cơm 6A.2 updated');
        expect(
          (await accountant.list()).items
              .singleWhere((p) => p.id == id)
              .version,
          2,
        );
        await expectLater(
          accountant.stockIn(
            productId: id,
            quantity: 1,
            referenceId: uuid.v7(),
          ),
          throwsA(
            isA<ProductApiException>().having(
              (error) => error.kind,
              'kind',
              ProductApiErrorKind.forbidden,
            ),
          ),
        );
        await expectLater(
          outsider.stock(id),
          throwsA(
            isA<ProductApiException>().having(
              (error) => error.kind,
              'kind',
              ProductApiErrorKind.notFound,
            ),
          ),
        );
        await expectLater(service().receive(id, 100), throwsA(timeout));
        await db.close();
        db = AppDatabase(NativeDatabase(file));
        expect(await service().pendingQuantity(id), 100);
        expect((await service().receive(id, 100)).quantity, 100);
        expect((await owner.stock(id)).quantity, 100);
        await editor.hide(id);
        expect(
          (await owner.list()).items.singleWhere((p) => p.id == id).isActive,
          isFalse,
        );
      },
    );
  }
}
