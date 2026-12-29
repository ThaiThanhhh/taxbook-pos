import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/features/sales/domain/cart_calc.dart';

const sandboxSalesPrefix = '{"sandbox_sales_scope":"';

String encodeSalesScope(String scope) => utf8
    .encode(scope)
    .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
    .join();

final class SalesDependencyMissing implements Exception {
  const SalesDependencyMissing();
}

/// Called inside SaveOrder's SQLite transaction. The marker never leaves the
/// device; legacy and fake workers are forbidden from selecting marked rows.
final class SandboxSalesQueue {
  SandboxSalesQueue({
    required this.database,
    required this.catalogScope,
    required this.isCurrentSession,
    required this.newId,
  });

  final AppDatabase database;
  final String catalogScope;
  final bool Function() isCurrentSession;
  final String Function() newId;
  String get scope => encodeSalesScope(catalogScope);

  void checkSession() {
    if (!isCurrentSession()) throw const SalesDependencyMissing();
  }

  Future<bool> _tableExists(String table) async =>
      (await database
          .customSelect(
            'SELECT 1 FROM sqlite_master WHERE type = ? AND name = ?',
            variables: [const Variable('table'), Variable(table)],
          )
          .getSingleOrNull()) !=
      null;

  Future<void> ensureReceipts() => database.customStatement('''
    CREATE TABLE IF NOT EXISTS sandbox_sales_receipts (
      operation_id TEXT PRIMARY KEY, scope TEXT NOT NULL,
      sale_id TEXT, status TEXT NOT NULL, reason TEXT, review_id TEXT
    )
  ''');

  Future<String?> acceptedSaleId(String localOrderId) async {
    checkSession();
    await ensureReceipts();
    final row = await database
        .customSelect(
          '''
      SELECT r.sale_id FROM sandbox_sales_receipts r
      JOIN orders o ON o.idempotency_key=r.operation_id
      WHERE r.scope=? AND o.id=? AND r.status IN ('SYNCED','INVOICED','CANCELED','REFUNDED')
    ''',
          variables: [Variable(scope), Variable(localOrderId)],
        )
        .getSingleOrNull();
    checkSession();
    return row?.readNullable<String>('sale_id');
  }

  Future<void> recordReceipt(
    String operation, {
    required String status,
    String? saleId,
    String? reason,
    String? reviewId,
  }) async {
    checkSession();
    await database.customStatement(
      '''
      INSERT INTO sandbox_sales_receipts(operation_id,scope,sale_id,status,reason,review_id)
      VALUES (?,?,?,?,?,?)
      ON CONFLICT(operation_id) DO UPDATE SET sale_id=excluded.sale_id,
        status=excluded.status, reason=excluded.reason, review_id=excluded.review_id
      WHERE sandbox_sales_receipts.scope=excluded.scope
    ''',
      [operation, scope, saleId, status, reason, reviewId],
    );
  }

  /// Missing/unconfirmed products keep the cart in place. A previously
  /// accepted but now inactive product can still replay a lost Sales ACK.
  Future<void> requireKnownProducts(Iterable<String> ids) async {
    checkSession();
    if (!await _tableExists('remote_catalog_read'))
      throw const SalesDependencyMissing();
    for (final id in ids.toSet()) {
      final known = await database
          .customSelect(
            'SELECT 1 FROM remote_catalog_read WHERE scope=? AND id=?',
            variables: [Variable(catalogScope), Variable(id)],
          )
          .getSingleOrNull();
      if (known == null) throw const SalesDependencyMissing();
    }
    checkSession();
  }

  Future<bool> hasPendingDependencies(Iterable<String> ids) async {
    checkSession();
    if (!await _tableExists('sandbox_catalog_pending')) return false;
    for (final id in ids.toSet()) {
      final pending = await database
          .customSelect(
            r'''
        SELECT 1 FROM sandbox_catalog_pending WHERE scope=? AND
         (slot=? OR (slot='create' AND json_extract(payload,'$.id')=?))
      ''',
            variables: [
              Variable(catalogScope),
              Variable('stock:$id'),
              Variable(id),
            ],
          )
          .getSingleOrNull();
      if (pending != null) return true;
    }
    checkSession();
    return false;
  }

  Future<String> makePayload({
    required String operationId,
    required String tempNumber,
    required List<CartLine> lines,
    required int discountVnd,
    required int totalVnd,
    required PaymentMethod paymentMethod,
    required String createdAt,
  }) async {
    const maxMoney = 9007199254740991;
    final gross = lines.fold(
      BigInt.zero,
      (amount, line) =>
          amount + BigInt.from(line.unitPriceVnd) * BigInt.from(line.quantity),
    );
    if (discountVnd < 0 ||
        totalVnd < 0 ||
        gross > BigInt.from(maxMoney) ||
        gross - BigInt.from(discountVnd) != BigInt.from(totalVnd) ||
        lines.any((line) => line.quantity <= 0 || line.quantity > 2147483647)) {
      throw const FormatException('Invalid Sales amount or quantity');
    }
    final ids = lines.map((line) => line.productId);
    await requireKnownProducts(ids);
    await ensureReceipts();
    await database.customStatement('''
      CREATE TABLE IF NOT EXISTS sandbox_sales_devices (
        scope TEXT PRIMARY KEY, device_id TEXT NOT NULL, seq INTEGER NOT NULL
      )
    ''');
    final existing = await database
        .customSelect(
          'SELECT device_id,seq FROM sandbox_sales_devices WHERE scope=?',
          variables: [Variable(scope)],
        )
        .getSingleOrNull();
    final device = existing?.read<String>('device_id') ?? newId();
    final seq = (existing?.read<int>('seq') ?? 0) + 1;
    if (seq > 2147483647) throw StateError('Sales sequence exhausted');
    await database.customStatement(
      '''
      INSERT INTO sandbox_sales_devices(scope,device_id,seq) VALUES (?,?,?)
      ON CONFLICT(scope) DO UPDATE SET seq=excluded.seq
    ''',
      [scope, device, seq],
    );
    checkSession();
    return jsonEncode({
      'sandbox_sales_scope': scope,
      'device_id': device,
      'sales': [
        {
          'client_op_id': operationId,
          'local_seq': seq,
          'client_created_at': createdAt,
          'tmp_number': tempNumber,
          'discount_vnd': discountVnd,
          'items': [
            for (final line in lines)
              {
                'product_id': line.productId,
                'qty': line.quantity,
                'unit_price_vnd': line.unitPriceVnd,
              },
          ],
          'payments': [
            {
              'method': paymentMethod == PaymentMethod.cash
                  ? 'CASH'
                  : 'QR_TRANSFER',
              'amount_vnd': totalVnd,
            },
          ],
        },
      ],
    });
  }
}
