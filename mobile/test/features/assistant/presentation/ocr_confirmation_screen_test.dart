import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';
import 'package:dt13_pos/features/assistant/presentation/ocr_confirmation_screen.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/expense_tax_details.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturingLedgerRepository extends LedgerRepository {
  _CapturingLedgerRepository(super._api);

  LedgerEntry? createdEntry;
  String? confirmedExpenseId;
  final List<String?> createKeys = [];
  final List<String?> confirmKeys = [];
  int failCreateAttempts = 0;
  int failConfirmAttempts = 0;

  @override
  Future<String> createOcrExpense(
    LedgerEntry entry, {
    String? idempotencyKey,
  }) async {
    createKeys.add(idempotencyKey);
    if (failCreateAttempts > 0) {
      failCreateAttempts--;
      throw const LedgerException(
        'Cần kết nối mạng để ghi sổ chi phí.',
        kind: LedgerErrorKind.offline,
      );
    }
    createdEntry = entry;
    return 'expense-1';
  }

  @override
  Future<void> confirmExpense(
    String expenseId, {
    String? paymentMethod,
    ExpenseTaxDetails? taxDetails,
    String? idempotencyKey,
  }) async {
    confirmKeys.add(idempotencyKey);
    if (failConfirmAttempts > 0) {
      failConfirmAttempts--;
      throw const LedgerException(
        'Cần kết nối mạng để ghi sổ chi phí.',
        kind: LedgerErrorKind.offline,
      );
    }
    confirmedExpenseId = expenseId;
  }
}

class _ExpenseApiAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = options.path == '/expenses'
        ? {'id': 'expense-ocr-1'}
        : {'id': 'expense-ocr-1', 'confirmed': true};
    return ResponseBody.fromString(
      jsonEncode(body),
      options.path == '/expenses' ? 201 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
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

  Widget buildScreen({OcrInvoiceResult data = initialData}) {
    return ProviderScope(
      overrides: [ledgerRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        home: OcrConfirmationScreen(
          initialData: data,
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
    expect(find.text('Ảnh hóa đơn bị mờ hoặc thiếu nét'), findsNothing);
  });

  testWidgets('hiện banner cảnh báo ảnh mờ khi OCR trả về LOW_QUALITY', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildScreen(
        data: const OcrInvoiceResult(
          filename: 'blur.png',
          invoiceDate: '20/12/2026',
          totalAmount: 120000,
          needUserConfirmation: true,
          isLowQuality: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ảnh hóa đơn bị mờ hoặc thiếu nét'), findsOneWidget);
    expect(
      find.textContaining('Kết quả nhận diện có thể thiếu chính xác'),
      findsOneWidget,
    );
    expect(find.text('Chuyển sang Nhập chi phí tay'), findsOneWidget);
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
    expect(repository.createKeys.single, isNotNull);
    expect(repository.confirmKeys.single, isNotNull);
  });

  testWidgets('thử lại sau lỗi confirm tái sử dụng đúng Idempotency-Key cũ', (
    tester,
  ) async {
    repository.failConfirmAttempts = 1;
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
    await tester.pumpAndSettle();
    expect(find.text('Cần kết nối mạng để ghi sổ chi phí.'), findsOneWidget);
    expect(repository.createKeys, hasLength(1));
    expect(repository.confirmKeys, hasLength(1));

    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
    await tester.pumpAndSettle();
    expect(repository.createKeys, hasLength(1));
    expect(repository.confirmKeys, hasLength(2));
    expect(repository.confirmKeys[0], isNotNull);
    expect(repository.confirmKeys[1], repository.confirmKeys[0]);
  });

  testWidgets('thử lại sau lỗi create giữ nguyên Idempotency-Key cũ', (
    tester,
  ) async {
    repository.failCreateAttempts = 1;
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
    await tester.pumpAndSettle();
    expect(find.text('Cần kết nối mạng để ghi sổ chi phí.'), findsOneWidget);

    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
    await tester.pumpAndSettle();
    expect(repository.createKeys, hasLength(2));
    expect(repository.createKeys[0], isNotNull);
    expect(repository.createKeys[1], repository.createKeys[0]);
  });

  testWidgets(
    'giữ Idempotency-Key theo payload đang chờ khi sửa qua giá trị khác lỗi rồi quay lại giá trị cũ',
    (tester) async {
      repository.failCreateAttempts = 2;
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(2), '200000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(2), '150000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
      await tester.pumpAndSettle();

      expect(repository.createKeys, hasLength(3));
      expect(repository.createKeys[0], isNotNull);
      expect(repository.createKeys[1], isNot(repository.createKeys[0]));
      expect(repository.createKeys[2], repository.createKeys[0]);
    },
  );

  testWidgets('chấp nhận mốc tổng tiền trên cùng 9007199254740991', (
    tester,
  ) async {
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(2),
      '9007199254740991',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
    await tester.pumpAndSettle();

    expect(repository.createdEntry, isNotNull);
    expect(repository.createdEntry!.amountVnd, 9007199254740991);
    expect(repository.createKeys, hasLength(1));
  });

  testWidgets(
    'chặn 100.5, 9007199254740992 và 1e20 ngay ở form trước khi gọi repository',
    (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      for (final badInput in const [
        '100.5',
        '9007199254740992',
        '1e20',
        '100₫5',
        '1 2',
        '100₫₫',
        '₫100',
      ]) {
        await tester.enterText(find.byType(TextFormField).at(2), badInput);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Xác nhận & Ghi sổ chi phí'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Nhập số tiền nguyên VND hợp lệ'),
          findsOneWidget,
          reason: 'Phải hiện lỗi validate cho "$badInput"',
        );
        expect(
          repository.createKeys,
          isEmpty,
          reason: 'Không được gọi repository cho "$badInput"',
        );
        expect(repository.createdEntry, isNull);
      }
    },
  );

  testWidgets('hiển thị form OCR và xác nhận chi phí qua repository thật', (
    tester,
  ) async {
    const env = AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: 'http://localhost',
      enableHttpLog: false,
    );
    final adapter = _ExpenseApiAdapter();
    final apiDio = Dio(BaseOptions(baseUrl: 'http://localhost'))
      ..httpClientAdapter = adapter;
    final realRepository = LedgerRepository(
      ApiClient(env: env, tokenStorage: InMemoryTokenStorage(), dio: apiDio),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [ledgerRepositoryProvider.overrideWithValue(realRepository)],
        child: MaterialApp(
          home: OcrConfirmationScreen(
            initialData: initialData,
            imageBytes: Uint8List(0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Đối soát hóa đơn'), findsOneWidget);
    expect(
      find.text('Vui lòng kiểm tra lại thông tin AI đã nhận diện.'),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNWidgets(3));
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

    expect(adapter.requests, hasLength(2));
    expect(adapter.requests[0].path, '/expenses');
    expect(adapter.requests[0].data, {
      'date': '2026-11-05',
      'amount_vnd': 250000,
      'category': 'Văn phòng phẩm',
      'source': 'OCR',
    });
    expect(adapter.requests[1].path, '/expenses/expense-ocr-1/confirm');

    apiDio.close();
  });

  testWidgets('hiển thị danh sách warnings AI trả về trên màn đối soát', (
    tester,
  ) async {
    final parsed = OcrInvoiceResult.fromJson({
      'status': 'DRAFT',
      'confidence': 0.92,
      'draft': {
        'date': '2026-12-30',
        'amount_vnd': 5500000,
        'vendor': 'Công ty ABC',
      },
      'warnings': [
        {
          'code': 'CASH_OVER_5M',
          'message':
              'Khoản chi tiền mặt từ 5 triệu đồng không được trừ thuế TNCN.',
          'field': 'amount_vnd',
        },
        {
          'code': 'MISSING_TAX_CODE',
          'message': 'Chưa đọc được mã số thuế bên bán, vui lòng kiểm tra.',
        },
      ],
    });

    await tester.pumpWidget(buildScreen(data: parsed));
    await tester.pumpAndSettle();

    expect(find.text('Lưu ý cần kiểm tra'), findsOneWidget);
    expect(
      find.text('Khoản chi tiền mặt từ 5 triệu đồng không được trừ thuế TNCN.'),
      findsOneWidget,
    );
    expect(
      find.text('Chưa đọc được mã số thuế bên bán, vui lòng kiểm tra.'),
      findsOneWidget,
    );
  });
}
