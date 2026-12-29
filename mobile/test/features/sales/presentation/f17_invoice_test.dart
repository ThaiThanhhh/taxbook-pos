import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/sales/presentation/sales_order_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../support/auth_fakes.dart';

const _orderId = 'order-1';
const _tempNumber = 'A1-261113-0001';
const _createdAt = '2026-11-13T05:00:00.000Z';
const _httpsUrl = 'https://hoadondientu.example/lookup?id=order-1';
const _httpUrl = 'http://hoadondientu.example/lookup?id=order-1';

/// Mã giả kiểu cơ quan thuế. UI không được hiện chuỗi khớp mẫu này.
final _fakeTaxCode = RegExp(r'CQT|[A-Z]{2}/\d{2}E|\dC\d{2}T[A-Z]{2}');

final class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime nowUtc() => DateTime.utc(2026, 11, 14, 3, 45);
}

void _createLegacyOrders(
  void Function(String sql) execute, {
  required int userVersion,
  required bool compositeCounterKey,
}) {
  execute('PRAGMA user_version = $userVersion');
  execute('''
    CREATE TABLE orders (
      id TEXT NOT NULL PRIMARY KEY,
      idempotency_key TEXT NOT NULL UNIQUE,
      temp_number TEXT NOT NULL UNIQUE,
      payment_method TEXT NULL,
      discount_vnd INTEGER NOT NULL DEFAULT 0,
      total_vnd INTEGER NOT NULL,
      note TEXT NULL,
      created_at TEXT NOT NULL,
      device_prefix TEXT NOT NULL
    )
  ''');
  execute('''
    INSERT INTO orders (
      id, idempotency_key, temp_number, total_vnd, created_at, device_prefix
    ) VALUES (
      '$_orderId',
      '019a0000-0000-7000-8000-000000000001',
      '$_tempNumber',
      42000,
      '$_createdAt',
      'A1'
    )
  ''');
  final key = compositeCounterKey
      ? 'PRIMARY KEY (device_prefix, day_key)'
      : 'PRIMARY KEY (device_prefix)';
  execute('''
    CREATE TABLE device_counters (
      device_prefix TEXT NOT NULL,
      day_key TEXT NOT NULL,
      seq INTEGER NOT NULL,
      $key
    )
  ''');
}

Future<AppDatabase> _openLegacy({
  required int userVersion,
  required bool compositeCounterKey,
}) async {
  final db = AppDatabase(
    NativeDatabase.memory(
      setup: (raw) => _createLegacyOrders(
        raw.execute,
        userVersion: userVersion,
        compositeCounterKey: compositeCounterKey,
      ),
    ),
  );
  await db.open();
  return db;
}

Future<void> _expectMigrated(AppDatabase db) async {
  final version = await db.customSelect('PRAGMA user_version').getSingle();
  expect(version.read<int>('user_version'), db.schemaVersion);
  final row = await db
      .customSelect(
        'SELECT temp_number, invoice_status, invoice_code, lookup_url, '
        'cancel_reason, cancel_note, cancelled_at '
        'FROM orders',
      )
      .getSingle();
  expect(row.read<String>('temp_number'), _tempNumber);
  expect(row.readNullable<String>('invoice_status'), isNull);
  expect(row.readNullable<String>('invoice_code'), isNull);
  expect(row.readNullable<String>('lookup_url'), isNull);
  expect(row.readNullable<String>('cancel_reason'), isNull);
  expect(row.readNullable<String>('cancel_note'), isNull);
  expect(row.readNullable<String>('cancelled_at'), isNull);
  final columns = await db.customSelect('PRAGMA table_info(orders)').get();
  expect(
    columns.map((column) => column.read<String>('name')),
    containsAll([
      'invoice_status',
      'invoice_code',
      'lookup_url',
      'cancel_reason',
      'cancel_note',
      'cancelled_at',
    ]),
  );
  // v5: bảng bank_match_outbox tồn tại sau migration.
  final bankTable = await db
      .customSelect(
        'SELECT COUNT(*) AS n FROM sqlite_master '
        "WHERE type = 'table' AND name = 'bank_match_outbox'",
      )
      .getSingle();
  expect(bankTable.read<int>('n'), 1);
}

Future<AppDatabase> _seedCurrent({
  String? invoiceStatus,
  String? invoiceCode,
  String? lookupUrl,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.insertOrder(
    OrdersCompanion.insert(
      id: _orderId,
      idempotencyKey: '019a0000-0000-7000-8000-000000000001',
      tempNumber: _tempNumber,
      totalVnd: 42000,
      createdAt: _createdAt,
      devicePrefix: 'A1',
      invoiceStatus: Value(invoiceStatus),
      invoiceCode: Value(invoiceCode),
      lookupUrl: Value(lookupUrl),
    ),
  );
  return db;
}

Future<void> _pumpDetail(
  WidgetTester tester,
  AppDatabase db, {
  required bool online,
}) async {
  await tester.binding.setSurfaceSize(const Size(700, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      ...authTestOverrides(
        store: MemorySessionStore(session()),
        withClock: false,
      ),
      clockProvider.overrideWithValue(const _FixedClock()),
      networkOnlineProvider.overrideWith((ref) => Stream.value(online)),
    ],
  );
  addTearDown(container.dispose);
  final router = container.read(appRouterProvider);
  router.go(AppRoutes.historyDetailLocation(_orderId));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('v4 ledger queue survives alongside the v5 Drift queue', () async {
    final db = AppDatabase(NativeDatabase.memory(setup: (raw) {
      _createLegacyOrders(raw.execute, userVersion: 4, compositeCounterKey: true);
      raw.execute('''
        ALTER TABLE orders ADD COLUMN invoice_status TEXT;
        ALTER TABLE orders ADD COLUMN invoice_code TEXT;
        ALTER TABLE orders ADD COLUMN lookup_url TEXT;
        CREATE TABLE bank_match_outbox (
          idempotency_key TEXT PRIMARY KEY NOT NULL,
          line_id TEXT NOT NULL,
          payload_json TEXT NOT NULL,
          state TEXT NOT NULL CHECK (state IN ('PENDING', 'CONFLICT')),
          created_at TEXT NOT NULL,
          last_error_code TEXT
        );
        INSERT INTO bank_match_outbox
          VALUES ('key-1', 'line-1', '{}', 'PENDING', '2026-12-25', NULL);
      ''');
    }));
    addTearDown(db.close);
    await db.open();
    await _expectMigrated(db);
    expect(await db.select(db.bankMatchOutbox).get(), isEmpty);
    final retained = await db.customSelect(
      'SELECT idempotency_key, line_id, payload_json, state FROM ledger_bank_match_outbox',
    ).getSingle();
    expect(retained.data, {
      'idempotency_key': 'key-1',
      'line_id': 'line-1',
      'payload_json': '{}',
      'state': 'PENDING',
    });
  });

  test(
    'f17_migrate: DB v1 lên schema hiện tại, đơn còn, ba cột mới null',
    () async {
      // v2 đã dùng cho khóa device_counters. F17 là v3, migration chỉ ADD COLUMN.
      final fromV1 = await _openLegacy(
        userVersion: 1,
        compositeCounterKey: false,
      );
      try {
        await _expectMigrated(fromV1);
      } finally {
        await fromV1.close();
      }

      final fromV2 = await _openLegacy(
        userVersion: 2,
        compositeCounterKey: true,
      );
      try {
        await _expectMigrated(fromV2);
      } finally {
        await fromV2.close();
      }
    },
  );

  testWidgets(
    'f17_no_fake_code: không mã, không QR, không nút hỏi khi online',
    (tester) async {
      final db = await _seedCurrent();
      await _pumpDetail(tester, db, online: true);

      expect(
        find.text('Chưa có hóa đơn. Máy sẽ hỏi lại khi có mạng.'),
        findsOneWidget,
      );
      expect(find.byType(QrImageView), findsNothing);
      expect(find.text('Hỏi lại hóa đơn'), findsNothing);
      expect(find.text('Chưa có mạng, chưa hỏi được'), findsNothing);
      expect(find.textContaining(_fakeTaxCode), findsNothing);
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final value = text.data ?? text.textSpan?.toPlainText();
        expect(value, isNot(matches(_fakeTaxCode)));
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('f17_code_without_url: hiện mã đã lưu, không QR', (tester) async {
    final db = await _seedCurrent(invoiceCode: 'HD-261113-0001');
    await _pumpDetail(tester, db, online: true);
    expect(find.text('HD-261113-0001'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
    expect(
      find.text('Chưa có hóa đơn. Máy sẽ hỏi lại khi có mạng.'),
      findsNothing,
    );
  });

  testWidgets('f17_http_url: không QR, vẫn hiện mã nếu có', (tester) async {
    final db = await _seedCurrent(
      invoiceCode: 'HD-261113-0001',
      lookupUrl: _httpUrl,
    );
    await _pumpDetail(tester, db, online: true);
    expect(find.text('HD-261113-0001'), findsOneWidget);
    expect(find.text(_httpUrl), findsNothing);
    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('f17_https_url: QR đúng URL đã lưu', (tester) async {
    final db = await _seedCurrent(
      invoiceCode: 'HD-261113-0001',
      lookupUrl: _httpsUrl,
    );
    await _pumpDetail(tester, db, online: true);
    final qr = tester.widget<InvoiceLookupQr>(find.byType(InvoiceLookupQr));
    expect(qr.url, _httpsUrl);
    expect(
      find.descendant(
        of: find.byType(InvoiceLookupQr),
        matching: find.byType(QrImageView),
      ),
      findsOneWidget,
    );
    expect(find.text('HD-261113-0001'), findsOneWidget);
  });

  testWidgets('f17_offline_ask: nút tắt, không gọi mạng', (tester) async {
    final db = await _seedCurrent();
    await _pumpDetail(tester, db, online: false);
    expect(find.text('Chưa có mạng, chưa hỏi được'), findsOneWidget);
    expect(find.text('Hỏi lại hóa đơn'), findsNothing);
    final button = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Chưa có mạng, chưa hỏi được'),
    );
    expect(button.onPressed, isNull);
  });
}
