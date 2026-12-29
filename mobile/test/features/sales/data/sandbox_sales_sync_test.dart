import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/db/drift_order_write_dao.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/invoice/data/invoice_repository_dio.dart';
import 'package:dt13_pos/features/invoice/data/sandbox_invoice_by_sale.dart';
import 'package:dt13_pos/features/reports/data/reports_repository.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/utils/uuid_v7_id_generator.dart';
import 'package:dt13_pos/features/sales/data/cancel_order_repository_dio.dart';
import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:dt13_pos/features/sales/data/remote_product_catalog.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';
import 'package:dt13_pos/features/sales/domain/cart_calc.dart';
import 'package:dt13_pos/features/sales/domain/save_order.dart';
import 'package:dt13_pos/features/sync/data/drift_outbox_store.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_queue.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_remote.dart';
import 'package:dt13_pos/features/sync/domain/outbox_worker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

class _Clock implements Clock {
  DateTime time = DateTime.now().toUtc();
  @override
  DateTime nowUtc() => time;
}

void main() {
  test('invoice by sale never promotes pending or mismatched receipts', () {
    expect(
      SandboxInvoiceStatus.parse({
        'sale_id': 'sale',
        'issuance_status': 'PENDING',
        'invoice_id': 'job',
        'invoice': null,
      }, 'sale').waiting,
      isTrue,
    );
    final ack = {
      'sale_id': 'sale',
      'issuance_status': 'ISSUED',
      'invoice_id': 'issued',
      'invoice': {
        'id': 'issued',
        'sale_id': 'sale',
        'status': 'ISSUED',
        'series': 'MOCK-DEMO',
        'number': '0001',
        'issuance_mode': 'SANDBOX',
        'total_vnd': 135000,
      },
    };
    expect(SandboxInvoiceStatus.parse(ack, 'sale').totalVnd, 135000);
    expect(
      () => SandboxInvoiceStatus.parse(ack, 'other'),
      throwsFormatException,
    );
    expect(
      () => SandboxInvoiceStatus.parse({...ack, 'invoice': null}, 'sale'),
      throwsFormatException,
    );
  });
  test(
    'mixed results are matched by unique operation ID, not by HTTP or position',
    () {
      final result = parseSalesResults(
        {
          'results': [
            {
              'client_op_id': 'review',
              'status': 'PENDING_REVIEW',
              'review_id': 'r',
              'reason': 'CROSS_DAY',
            },
            {
              'client_op_id': 'accepted',
              'status': 'SYNCED',
              'sale_id': 's',
              'duplicate': true,
            },
            {
              'client_op_id': 'rejected',
              'status': 'REJECTED',
              'error': {
                'error': {'code': 'CONFLICT'},
              },
            },
            {'client_op_id': 'invalid', 'status': 'SYNCED'},
            {'client_op_id': 'repeat', 'status': 'SYNCED', 'sale_id': 'first'},
            {'client_op_id': 'repeat', 'status': 'SYNCED', 'sale_id': 'second'},
          ],
        },
        {'accepted', 'review', 'rejected', 'invalid', 'repeat'},
      );
      expect(result.keys.toSet(), {'accepted', 'review', 'rejected'});
      expect(result['accepted']?.saleId, 's');
      expect(result['review']?.reviewId, 'r');
      expect(result['rejected']?.reason, 'CONFLICT');
    },
  );

  test(
    'no server product ID means no order or outbox; sandbox rows never go to fake worker',
    () async {
      final directory = await Directory.systemTemp.createTemp('sandbox-sales-');
      final file = File('${directory.path}/sales.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      var dbClosed = false;
      addTearDown(() async {
        if (!dbClosed) await db.close();
        await directory.delete(recursive: true);
      });
      final clock = _Clock();
      final ids = UuidV7IdGenerator(clock);
      final queue = SandboxSalesQueue(
        database: db,
        catalogScope: 'scope',
        isCurrentSession: () => true,
        newId: ids.newId,
      );
      final save = SaveOrder(
        dao: DriftOrderWriteDao(db),
        clock: clock,
        ids: ids,
        devicePrefix: 'test',
        sandboxPayload: queue.makePayload,
      );
      const line = CartLine(
        productId: 'remote',
        name: 'Meal',
        unitPriceVnd: 45000,
        quantity: 3,
      );
      await expectLater(
        save([line], orderDiscountBp: 0, paymentMethod: PaymentMethod.cash),
        throwsA(isA<SalesDependencyMissing>()),
      );
      expect(await db.select(db.orders).get(), isEmpty);
      await RemoteProductCatalog(
        database: db,
        scope: 'scope',
        isCurrentSession: () => true,
        fetch: (_, _) async => ProductPageRemote(
          items: [
            ProductRemote(
              id: 'remote',
              name: 'Meal',
              unit: 'portion',
              priceVnd: 45000,
              sectorCode: ProductSectorCode.goodsDistribution,
              version: 1,
              isActive: true,
              updatedAt: clock.time,
            ),
          ],
        ),
      ).listForSale();
      final offlineCatalog = RemoteProductCatalog(
        database: db,
        scope: 'scope',
        isCurrentSession: () => true,
        fetch: (_, _) async =>
            throw const ProductApiException(ProductApiErrorKind.offline),
      );
      expect((await offlineCatalog.listForSale()).single.id, 'remote');
      final old = await SaveOrder(
        dao: DriftOrderWriteDao(db),
        clock: clock,
        ids: ids,
        devicePrefix: 'test',
      )([line], orderDiscountBp: 0, paymentMethod: PaymentMethod.cash);
      final accepted = await save(
        [line],
        orderDiscountBp: 0,
        paymentMethod: PaymentMethod.bankQr,
      );
      expect(
        (await DriftOutboxStore(
          db,
        ).takePending(limit: 10)).single.idempotencyKey,
        old.idempotencyKey,
      );
      final scoped = DriftOutboxStore(db, salesScope: queue.scope);
      expect(
        (await scoped.takePending(limit: 10)).single.idempotencyKey,
        accepted.idempotencyKey,
      );
      expect(
        await DriftOutboxStore(db, salesScope: 'other').takePending(limit: 10),
        isEmpty,
      );
      final payload = jsonDecode(accepted.payloadJson) as Map;
      final sale = (payload['sales'] as List).single as Map;
      final storage = InMemoryTokenStorage();
      await storage.saveAccessToken('test-access');
      final client = ApiClient(
        env: const AppEnv(
          flavor: Flavor.dev,
          apiBaseUrl: 'http://127.0.0.1:1/api/v1',
          enableHttpLog: false,
        ),
        tokenStorage: storage,
      );
      addTearDown(client.dio.close);
      var verified = false;
      final remote = SandboxSalesRemote(
        client,
        queue,
        loginId: 'current-login',
        verifySession: () async {
          verified = true;
          return false;
        },
      );
      final denied = await remote.send(
        accepted.payloadJson,
        accepted.idempotencyKey,
      );
      expect(verified, isTrue);
      expect(denied.statusCode, 401);
      expect(denied.retryable, isTrue);
      expect((await scoped.takePending(limit: 10)).single.idempotencyKey,
          accepted.idempotencyKey);
      const serverId = 'acknowledged-sale';
      var online = true;
      var invoiceStatus = 'PENDING';
      var attempts = 0;
      var http = 409;
      var errorCode = 'CONFLICT';
      final postedKeys = <String>[];
      client.dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        if (request.method == 'GET') {
          final body = request.path.startsWith('/sales/')
              ? {'id': serverId, 'status': 'SYNCED'}
              : {
                  'sale_id': serverId,
                  'issuance_status': invoiceStatus,
                  'invoice_id': 'reserved-id',
                  'attempts': attempts,
                  'invoice': null,
                };
          handler.resolve(Response(requestOptions: request, statusCode: 200, data: body));
          return;
        }
        expect(request.path, '/sales/$serverId/cancel');
        expect(request.data, {'reason': 'mistake: ghi chú'});
        final key = request.headers['Idempotency-Key'] as String;
        expect(Uuid.isValidUUID(fromString: key), isTrue);
        postedKeys.add(key);
        if (http == 200) {
          handler.resolve(Response(requestOptions: request, statusCode: 200,
            data: {'id': serverId, 'status': 'CANCELED'}));
          return;
        }
        handler.reject(DioException.badResponse(
          statusCode: http,
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: http,
            data: {'error': {'code': errorCode}}),
        ));
      }));
      CancelOrderRepositoryDio repo() => CancelOrderRepositoryDio(
        client, queue: queue, loginId: '', isOnline: () => online,
      );
      Future<CancelOrderResult> cancel(CancelOrderRepositoryDio adapter) => adapter.cancel(
        orderId: accepted.orderId, reason: CancelReason.mistake, note: ' ghi chú ',
      );
      expect(await repo().canCancel(accepted.orderId), isFalse);
      expect((await cancel(repo())).errorCode, CancelOrderResult.notEligible);
      expect(postedKeys, isEmpty);
      await queue.recordReceipt(accepted.idempotencyKey, status: 'SYNCED', saleId: serverId);
      expect(await repo().canCancel(accepted.orderId), isTrue);
      attempts = 1;
      expect(await repo().canCancel(accepted.orderId), isFalse);
      attempts = 0;
      invoiceStatus = 'ISSUED';
      expect(await repo().canCancel(accepted.orderId), isFalse);
      online = false;
      expect((await cancel(repo())).errorCode, CancelOrderResult.network);
      expect(postedKeys, isEmpty);
      online = true;
      final adapter = repo();
      final first = cancel(adapter);
      expect((await cancel(adapter)).errorCode, CancelOrderResult.inProgress);
      expect((await first).errorCode, CancelOrderResult.conflict);
      errorCode = 'PERIOD_LOCKED';
      expect((await cancel(repo())).errorCode, CancelOrderResult.periodLocked);
      http = 200;
      expect((await cancel(repo())).success, isTrue);
      expect(postedKeys, hasLength(3));
      expect(postedKeys.toSet(), hasLength(1));
      expect(sale['client_op_id'], accepted.idempotencyKey);
      expect(sale['payments'], [
        {'method': 'QR_TRANSFER', 'amount_vnd': 135000},
      ]);
      await db.customStatement(
        'CREATE TABLE sandbox_catalog_pending(scope TEXT, slot TEXT, payload TEXT)',
      );
      await db.customStatement(
        'INSERT INTO sandbox_catalog_pending VALUES (?,?,?)',
        ['scope', 'stock:remote', '{"quantity":100}'],
      );
      expect(await queue.hasPendingDependencies(['remote']), isTrue);
      expect(
        await queue.hasPendingDependencies(['different-product']),
        isFalse,
      );
      await db.close();
      dbClosed = true;
      final reopened = AppDatabase(NativeDatabase(file));
      try {
        expect(
          (await DriftOutboxStore(
            reopened,
            salesScope: queue.scope,
          ).takePending(limit: 10)).single.idempotencyKey,
          accepted.idempotencyKey,
        );
        expect(
          await DriftOutboxStore(
            reopened,
            salesScope: encodeSalesScope('another-account-and-household'),
          ).takePending(limit: 10),
          isEmpty,
        );
      } finally {
        await reopened.close();
      }
    },
  );

  if (Platform.environment['TAXBOOK_6A3_HTTP_SMOKE'] == '1') {
    test(
      'Dio/PostgreSQL lost Sales ACK: SQLite reopen, replay and no duplicate effects',
      () async {
        final token = Platform.environment['TAXBOOK_6A3_BEARER']!;
        final productId = Platform.environment['TAXBOOK_6A3_PRODUCT_ID']!;
        final storage = InMemoryTokenStorage();
        await storage.saveAccessToken(token);
        final client = ApiClient(
          env: const AppEnv(
            flavor: Flavor.dev,
            apiBaseUrl: 'http://127.0.0.1:3098/api/v1',
            enableHttpLog: false,
          ),
          tokenStorage: storage,
        );
        addTearDown(client.dio.close);
        final api = ProductApi(client);
        const uuid = Uuid();
        await api.create(
          ProductCreateRequest(
            id: productId,
            name: 'Cơm 6A.3',
            unit: 'phần',
            priceVnd: 45000,
            sectorCode: ProductSectorCode.goodsDistribution,
          ),
          idempotencyKey: uuid.v7(),
        );
        await api.stockIn(
          productId: productId,
          quantity: 100,
          referenceId: uuid.v7(),
        );
        final dir = await Directory.systemTemp.createTemp(
          'taxbook_sales_fixture_',
        );
        final file = File('${dir.path}/fixture.sqlite');
        var db = AppDatabase(NativeDatabase(file));
        addTearDown(() => db.close());
        final clock = _Clock();
        final ids = UuidV7IdGenerator(clock);
        SandboxSalesQueue queue() => SandboxSalesQueue(
          database: db,
          catalogScope: 'fixture',
          isCurrentSession: () => true,
          newId: ids.newId,
        );
        await RemoteProductCatalog(
          database: db,
          scope: 'fixture',
          isCurrentSession: () => true,
          fetch: (cursor, since) =>
              api.list(cursor: cursor, updatedSince: since),
        ).listForSale();
        final saved =
            await SaveOrder(
              dao: DriftOrderWriteDao(db),
              clock: clock,
              ids: ids,
              devicePrefix: 'test',
              sandboxPayload: queue().makePayload,
            )(
              [
                CartLine(
                  productId: productId,
                  name: 'Cơm 6A.3',
                  unitPriceVnd: 45000,
                  quantity: 3,
                ),
              ],
              orderDiscountBp: 0,
              paymentMethod: PaymentMethod.cash,
            );
        var drop = true;
        client.dio.interceptors.add(
          InterceptorsWrapper(
            onResponse: (response, handler) {
              if (drop &&
                  response.requestOptions.path == '/sync/sales' &&
                  response.statusCode == 200) {
                drop = false;
                handler.reject(
                  DioException(
                    requestOptions: response.requestOptions,
                    type: DioExceptionType.receiveTimeout,
                  ),
                );
              } else {
                handler.next(response);
              }
            },
          ),
        );
        SandboxSalesRemote remote() =>
            SandboxSalesRemote(client, queue(), loginId: '');
        OutboxWorker worker() => OutboxWorker(
          store: DriftOutboxStore(db, salesScope: queue().scope),
          remote: remote(),
          clock: clock,
          random: Random(1),
        );
        expect(
          (await worker().run()).outcomes.single.state,
          OutboxState.failedRetryable,
        );
        expect((await api.stock(productId)).quantity, 97);
        await db.close();
        db = AppDatabase(NativeDatabase(file));
        clock.time = clock.time.add(const Duration(minutes: 1));
        final outcome = (await worker().run()).outcomes.single;
        expect(outcome.state, OutboxState.done);
        final receipt = await db
            .customSelect('SELECT sale_id,status FROM sandbox_sales_receipts')
            .getSingle();
        expect(receipt.read<String>('sale_id'), outcome.orderId);
        expect(receipt.read<String>('status'), 'SYNCED');
        final retries = await Future.wait(
          List.generate(
            2,
            (_) => remote().send(saved.payloadJson, saved.idempotencyKey),
          ),
        );
        expect(retries.map((r) => r.orderId), everyElement(outcome.orderId));
        expect((await api.stock(productId)).quantity, 97);
        if (Platform.environment['TAXBOOK_6A4_INVOICE_SMOKE'] == '1') {
          final saleId = await queue().acceptedSaleId(saved.orderId);
          expect(saleId, outcome.orderId);
          final invoiceApi = SandboxInvoiceBySale(client, loginId: '');
          var receipt = await invoiceApi.read(saleId!);
          expect(receipt.status, 'PENDING');
          await File(
            Platform.environment['TAXBOOK_6A4_READY_FILE']!,
          ).writeAsString(saleId);
          for (var i = 0; receipt.waiting && i < 60; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            receipt = await invoiceApi.read(saleId);
          }
          expect(receipt.status, 'ISSUED');
          expect(receipt.code, startsWith('MOCK-DEMO '));
          expect(receipt.totalVnd, 135000);
          final invoices = (await InvoiceRepositoryDio(
            client,
          ).listInvoices()).data;
          final listed = invoices
              .where((invoice) => invoice.orderId == saleId)
              .single;
          expect(listed.id, receipt.invoiceId);
          expect(listed.totalVnd, 135000);
          final accountingNow = DateTime.now().toUtc().add(
            const Duration(hours: 7),
          );
          final revenue = await ReportsRepository(client).getDailyProfit(
            DateTime(
              accountingNow.year,
              accountingNow.month,
              accountingNow.day,
            ),
          );
          expect(revenue.revenueVnd, 135000);
          expect((await api.stock(productId)).quantity, 97);
        }
      },
    );
  }
}
