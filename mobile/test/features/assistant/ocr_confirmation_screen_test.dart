import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';
import 'package:dt13_pos/features/assistant/presentation/ocr_confirmation_screen.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingLedgerRepository extends LedgerRepository {
  _CapturingLedgerRepository(super._api);

  LedgerEntry? createdEntry;
  String? confirmedExpenseId;
  final List<String> createKeys = [];
  final List<String> confirmKeys = [];
  bool failCreateOnce = false;

  @override
  Future<String> createOcrExpense(
    LedgerEntry entry, {
    required String idempotencyKey,
  }) async {
    createdEntry = entry;
    createKeys.add(idempotencyKey);
    if (failCreateOnce) {
      failCreateOnce = false;
      throw const LedgerException('temporary failure');
    }
    return 'expense-1';
  }

  @override
  Future<void> confirmExpense(
    String expenseId, {
    required String idempotencyKey,
  }) async {
    confirmedExpenseId = expenseId;
    confirmKeys.add(idempotencyKey);
  }
}

void main() {
  const initialData = OcrInvoiceResult(
    filename: 'invoice.png',
    taxCode: '0123456789',
    invoiceDate: '05/11/2026',
    totalAmount: 150000,
    needUserConfirmation: true,
  );

  late Dio dio;
  late _CapturingLedgerRepository repository;

  setUp(() {
    const env = AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: 'http://localhost',
      enableHttpLog: false,
    );
    dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
    repository = _CapturingLedgerRepository(
      ApiClient(env: env, tokenStorage: InMemoryTokenStorage(), dio: dio),
    );
  });

  tearDown(() {
    dio.close(force: true);
  });

  Widget buildScreen() {
    return ProviderScope(
      overrides: [ledgerRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        home: OcrConfirmationScreen(
          initialData: initialData,
          imageBytes: Uint8List(0),
        ),
      ),
    );
  }

  testWidgets('hiển thị thông tin nhận diện trong các trường của form', (
    tester,
  ) async {
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    final fields = tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .toList();
    expect(fields, hasLength(3));
    expect(fields[0].controller?.text, '0123456789');
    expect(fields[1].controller?.text, '05/11/2026');
    expect(fields[2].controller?.text, '150000');
    expect(
      find.text('Vui lòng kiểm tra lại thông tin AI đã nhận diện.'),
      findsOneWidget,
    );
  });

  testWidgets('ghi bút toán theo tổng tiền và danh mục đã chỉnh sửa', (
    tester,
  ) async {
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(2), '250.000');
    await tester.scrollUntilVisible(
      find.byType(DropdownButtonFormField<String>),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Văn phòng phẩm').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
    await tester.pumpAndSettle();

    final entry = repository.createdEntry;
    expect(entry, isNotNull);
    expect(entry!.book, 'EXPENSE');
    expect(entry.type, 'EXPENSE');
    expect(entry.refType, 'EXPENSE');
    expect(entry.entryDate, '2026-11-05');
    expect(entry.amountVnd, 250000);
    expect(entry.category, 'Văn phòng phẩm');
    expect(entry.note, '0123456789');
    expect(repository.confirmedExpenseId, 'expense-1');
    expect(repository.createKeys.single, isNotEmpty);
    expect(repository.confirmKeys.single, isNotEmpty);
    expect(repository.createKeys.single, isNot(repository.confirmKeys.single));
  });

  testWidgets('giữ nguyên idempotency key khi tạo chi phí được retry', (
    tester,
  ) async {
    repository.failCreateOnce = true;
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(DropdownButtonFormField<String>),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Văn phòng phẩm').last);
    await tester.pumpAndSettle();

    final submit = find.text('Xác nhận & Ghi sổ chi phí');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    // The first request fails and shows a SnackBar above the bottom action.
    // Let it dismiss before tapping the retry button to avoid hitting the
    // transient overlay instead of the button.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      submit,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(repository.createKeys, hasLength(2));
    expect(repository.createKeys.first, repository.createKeys.last);
  });
}
