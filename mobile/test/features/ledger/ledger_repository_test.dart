import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/expense_tax_details.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler = ResponseBody Function(RequestOptions options);

/// Adapter giả: không gọi mạng, trả đúng thứ ta cấu hình.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final _Handler _handler;
  final List<RequestOptions> requests = [];
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

const _env = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost',
  enableHttpLog: false,
);

ResponseBody _json(Object body, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

(LedgerRepository, _FakeAdapter) _build(_Handler handler) {
  final adapter = _FakeAdapter(handler);
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = adapter;
  final api = ApiClient(
    env: _env,
    tokenStorage: InMemoryTokenStorage(),
    dio: dio,
  );
  return (LedgerRepository(api), adapter);
}

void main() {
  const entryJson = {
    'id': 'e1',
    'book': 'REVENUE',
    'entry_date': '2026-11-05',
    'type': 'REVENUE',
    'amount_vnd': 90000,
    'ref_type': 'SALE',
    'ref_id': 's1',
  };

  test('gửi đúng đường dẫn và tham số lọc', () async {
    final (repo, adapter) = _build(
      (_) => _json({
        'items': [entryJson],
        'next_cursor': null,
      }),
    );

    await repo.getLedgerPage(
      book: 'REVENUE',
      from: DateTime(2026, 11, 5),
      to: DateTime(2026, 11, 5),
    );

    final request = adapter.lastRequest!;
    expect(request.path, '/ledger');
    expect(request.queryParameters, containsPair('book', 'REVENUE'));
    expect(request.queryParameters, containsPair('from', '2026-11-05'));
    expect(request.queryParameters, containsPair('to', '2026-11-05'));
    expect(
      request.queryParameters,
      containsPair('limit', LedgerRepository.pageSize),
    );
  });

  test('đọc được danh sách và next_cursor', () async {
    final (repo, _) = _build(
      (_) => _json({
        'items': [entryJson],
        'next_cursor': 'abc',
      }),
    );

    final page = await repo.getLedgerPage();

    expect(page.items, hasLength(1));
    expect(page.items.first.amountVnd, 90000);
    expect(page.nextCursor, 'abc');
    expect(page.hasMore, isTrue);
  });

  test('gửi cursor khi tải trang tiếp theo', () async {
    final (repo, adapter) = _build(
      (_) => _json({
        'items': [entryJson],
        'next_cursor': null,
      }),
    );

    final page = await repo.getLedgerPage(
      book: 'REVENUE',
      from: DateTime(2026, 11, 5),
      to: DateTime(2026, 11, 5),
      cursor: 'cursor-page-2',
    );

    expect(adapter.lastRequest?.queryParameters['cursor'], 'cursor-page-2');
    expect(page.nextCursor, isNull);
    expect(page.hasMore, isFalse);
  });

  test('next_cursor null nghĩa là hết dữ liệu', () async {
    final (repo, _) = _build(
      (_) => _json({'items': <Object>[], 'next_cursor': null}),
    );

    final page = await repo.getLedgerPage();

    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('403 đổi thành lỗi không có quyền', () async {
    final (repo, _) = _build(
      (_) => _json({
        'error': {'code': 'FORBIDDEN', 'message': 'x', 'trace_id': 't'},
      }, status: 403),
    );

    await expectLater(
      repo.getLedgerPage(),
      throwsA(
        isA<LedgerException>().having(
          (e) => e.kind,
          'kind',
          LedgerErrorKind.forbidden,
        ),
      ),
    );
  });

  test('401 đổi thành lỗi hết phiên', () async {
    final (repo, _) = _build(
      (_) => _json({
        'error': {'code': 'UNAUTHENTICATED', 'message': 'x', 'trace_id': 't'},
      }, status: 401),
    );

    await expectLater(
      repo.getLedgerPage(),
      throwsA(
        isA<LedgerException>().having(
          (e) => e.kind,
          'kind',
          LedgerErrorKind.unauthenticated,
        ),
      ),
    );
  });

  test('mất kết nối đổi thành lỗi offline', () async {
    final (repo, _) = _build(
      (options) => throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      ),
    );

    await expectLater(
      repo.getLedgerPage(),
      throwsA(
        isA<LedgerException>().having(
          (e) => e.kind,
          'kind',
          LedgerErrorKind.offline,
        ),
      ),
    );
  });

  test('lỗi 500 không bị gọi nhầm là mất mạng', () async {
    final (repo, _) = _build((_) => _json({'error': 'boom'}, status: 500));

    await expectLater(
      repo.getLedgerPage(),
      throwsA(
        isA<LedgerException>().having(
          (e) => e.kind,
          'kind',
          LedgerErrorKind.other,
        ),
      ),
    );
  });

  test('phản hồi thiếu trường bắt buộc thành lỗi có nghĩa', () async {
    final (repo, _) = _build(
      (_) => _json({
        'items': [
          {'id': 'e1'},
        ],
      }),
    );

    await expectLater(
      repo.getLedgerPage(),
      throwsA(
        isA<LedgerException>().having(
          (e) => e.kind,
          'kind',
          LedgerErrorKind.other,
        ),
      ),
    );
  });

  test('tạo chi phí OCR rồi xác nhận để ghi sổ', () async {
    final (repo, adapter) = _build(
      (options) => options.path == '/expenses'
          ? _json({'id': 'expense-1'}, status: 201)
          : _json({'id': 'expense-1', 'confirmed': true}),
    );
    const entry = LedgerEntry(
      id: 'ocr-entry',
      book: 'EXPENSE',
      entryDate: '2026-11-05',
      type: 'EXPENSE',
      amountVnd: 150000,
      refType: 'EXPENSE',
      category: 'Văn phòng phẩm',
    );

    final expenseId = await repo.createOcrExpense(
      entry,
      idempotencyKey: 'create-key-1',
    );
    await repo.confirmExpense(expenseId, idempotencyKey: 'confirm-key-1');

    expect(expenseId, 'expense-1');
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests[0].path, '/expenses');
    expect(adapter.requests[0].headers['Idempotency-Key'], 'create-key-1');
    expect(adapter.requests[0].data, {
      'date': '2026-11-05',
      'amount_vnd': 150000,
      'category': 'Văn phòng phẩm',
      'source': 'OCR',
    });
    expect(adapter.requests[1].path, '/expenses/expense-1/confirm');
    expect(adapter.requests[1].headers['Idempotency-Key'], 'confirm-key-1');
  });

  test('tự sinh Idempotency-Key dạng UUID nếu caller không truyền', () async {
    final (repo, adapter) = _build(
      (options) => options.path == '/expenses'
          ? _json({'id': 'expense-1'}, status: 201)
          : _json({'id': 'expense-1', 'confirmed': true}),
    );
    const entry = LedgerEntry(
      id: 'ocr-entry',
      book: 'EXPENSE',
      entryDate: '2026-11-05',
      type: 'EXPENSE',
      amountVnd: 150000,
      refType: 'EXPENSE',
      category: 'Văn phòng phẩm',
    );

    await repo.createOcrExpense(entry);
    await repo.confirmExpense('expense-1');

    final createKey = adapter.requests[0].headers['Idempotency-Key'] as String?;
    final confirmKey =
        adapter.requests[1].headers['Idempotency-Key'] as String?;
    expect(createKey, isNotNull);
    expect(createKey, isNotEmpty);
    expect(confirmKey, isNotNull);
    expect(confirmKey, isNotEmpty);
    expect(createKey, isNot(confirmKey));
  });

  test('409 PERIOD_LOCKED đổi thành lỗi kỳ kế toán đã khóa', () async {
    final (repo, _) = _build(
      (_) => _json({
        'error': {'code': 'PERIOD_LOCKED', 'message': 'locked'},
      }, status: 409),
    );
    const entry = LedgerEntry(
      id: 'ocr-entry',
      book: 'EXPENSE',
      entryDate: '2026-11-05',
      type: 'EXPENSE',
      amountVnd: 150000,
      refType: 'EXPENSE',
      category: 'Văn phòng phẩm',
    );

    await expectLater(
      repo.createOcrExpense(entry),
      throwsA(
        isA<LedgerException>().having(
          (e) => e.kind,
          'kind',
          LedgerErrorKind.periodLocked,
        ),
      ),
    );
  });

  test('422 đổi thành lỗi dữ liệu không hợp lệ', () async {
    final (repo, _) = _build(
      (_) => _json({
        'error': {'code': 'VALIDATION_FAILED', 'message': 'invalid'},
      }, status: 422),
    );

    await expectLater(
      repo.confirmExpense('expense-1'),
      throwsA(
        isA<LedgerException>().having(
          (e) => e.kind,
          'kind',
          LedgerErrorKind.validationFailed,
        ),
      ),
    );
  });

  test('getLedgerPage gửi thêm tham số type và search đã trim', () async {
    final (repo, adapter) = _build(
      (_) => _json({
        'items': [entryJson],
        'next_cursor': null,
      }),
    );

    await repo.getLedgerPage(
      book: 'EXPENSE',
      type: 'EXPENSE',
      search: '  tiền điện  ',
    );

    final request = adapter.lastRequest!;
    expect(request.queryParameters, containsPair('type', 'EXPENSE'));
    expect(request.queryParameters, containsPair('search', 'tiền điện'));
  });

  test('confirmExpense gửi kèm payment_method và tax_details', () async {
    final (repo, adapter) = _build(
      (_) => _json({'id': 'expense-1', 'confirmed': true}),
    );

    await repo.confirmExpense(
      'expense-1',
      paymentMethod: 'BANK_TRANSFER',
      taxDetails: const ExpenseTaxDetails(
        businessRelated: true,
        documentType: ExpenseDocumentType.INVOICE,
        documentNumber: 'HD-2026-009',
        expenseKind: ExpenseKind.ORDINARY,
        sectorCode: 'SERVICE',
      ),
      idempotencyKey: 'confirm-with-details',
    );

    final request = adapter.lastRequest!;
    expect(request.path, '/expenses/expense-1/confirm');
    expect(request.headers['Idempotency-Key'], 'confirm-with-details');
    expect(request.data, {
      'payment_method': 'BANK_TRANSFER',
      'tax_details': {
        'business_related': true,
        'document_type': 'INVOICE',
        'document_number': 'HD-2026-009',
        'expense_kind': 'ORDINARY',
        'sector_code': 'SERVICE',
      },
    });
  });

  test(
    'updateExpenseTaxDetails gọi PATCH /expenses/{id}/tax-details kèm Idempotency-Key',
    () async {
      final (repo, adapter) = _build((_) => _json({'id': 'expense-1'}));

      await repo.updateExpenseTaxDetails(
        expenseId: 'expense-1',
        details: const ExpenseTaxDetails(
          businessRelated: true,
          documentType: ExpenseDocumentType.INVOICE,
          documentNumber: 'HD-123',
          expenseKind: ExpenseKind.ORDINARY,
        ),
        idempotencyKey: 'patch-tax-details-1',
      );

      final request = adapter.lastRequest!;
      expect(request.method, 'PATCH');
      expect(request.path, '/expenses/expense-1/tax-details');
      expect(request.headers['Idempotency-Key'], 'patch-tax-details-1');
      expect(request.data, {
        'business_related': true,
        'document_type': 'INVOICE',
        'document_number': 'HD-123',
        'expense_kind': 'ORDINARY',
      });
    },
  );

  test(
    'updateExpenseTaxDetails dịch 409 PERIOD_LOCKED thành periodLocked',
    () async {
      final (repo, _) = _build(
        (_) => _json({
          'error': {'code': 'PERIOD_LOCKED', 'message': 'locked'},
        }, status: 409),
      );

      await expectLater(
        repo.updateExpenseTaxDetails(
          expenseId: 'expense-1',
          details: const ExpenseTaxDetails(
            documentType: ExpenseDocumentType.OTHER,
          ),
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.periodLocked,
          ),
        ),
      );
    },
  );

  test(
    'createManualExpense gửi POST /expenses với source MANUAL, vendor, payment_method và Idempotency-Key',
    () async {
      final (repo, adapter) = _build(
        (_) => _json({'id': 'exp-manual-1', 'confirmed': true}, status: 201),
      );

      final id = await repo.createManualExpense(
        date: DateTime(2026, 12, 24),
        amountVnd: 450000,
        category: 'Nhập hàng',
        vendor: 'Đại lý Minh Tâm',
        paymentMethod: 'BANK_TRANSFER',
        idempotencyKey: 'manual-key-1',
      );

      expect(id, 'exp-manual-1');
      final request = adapter.lastRequest!;
      expect(request.method, 'POST');
      expect(request.path, '/expenses');
      expect(request.headers['Idempotency-Key'], 'manual-key-1');
      expect(request.data, {
        'date': '2026-12-24',
        'amount_vnd': 450000,
        'category': 'Nhập hàng',
        'vendor': 'Đại lý Minh Tâm',
        'source': 'MANUAL',
        'payment_method': 'BANK_TRANSFER',
      });
    },
  );

  test(
    'createManualExpense chấp nhận payment_method CASH và từ chối giá trị ngoài hợp đồng',
    () async {
      final (repo, adapter) = _build(
        (_) => _json({'id': 'exp-cash-1', 'confirmed': true}, status: 201),
      );

      await repo.createManualExpense(
        date: DateTime(2026, 12, 24),
        amountVnd: 150000,
        category: 'Nhập hàng',
        paymentMethod: 'CASH',
      );

      expect(adapter.lastRequest!.data, {
        'date': '2026-12-24',
        'amount_vnd': 150000,
        'category': 'Nhập hàng',
        'source': 'MANUAL',
        'payment_method': 'CASH',
      });

      await expectLater(
        repo.createManualExpense(
          date: DateTime(2026, 12, 24),
          amountVnd: 150000,
          category: 'Nhập hàng',
          paymentMethod: 'CARD',
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.validationFailed,
          ),
        ),
      );
    },
  );

  test(
    'createManualExpense bỏ qua vendor khi rỗng và tự sinh Idempotency-Key',
    () async {
      final (repo, adapter) = _build(
        (_) => _json({'id': 'exp-manual-2', 'confirmed': true}, status: 201),
      );

      await repo.createManualExpense(
        date: DateTime(2026, 12, 24),
        amountVnd: 120000,
        category: 'Điện / Nước',
        vendor: '   ',
      );

      final request = adapter.lastRequest!;
      final key = request.headers['Idempotency-Key'] as String?;
      expect(key, isNotNull);
      expect(key, isNotEmpty);
      expect(request.data, {
        'date': '2026-12-24',
        'amount_vnd': 120000,
        'category': 'Điện / Nước',
        'source': 'MANUAL',
      });
    },
  );

  test(
    'createManualExpense chấp nhận biên 9007199254740991 và từ chối số tiền vượt giới hạn hoặc <= 0',
    () async {
      final (repo, adapter) = _build(
        (_) => _json({'id': 'exp-x'}, status: 201),
      );

      await repo.createManualExpense(
        date: DateTime(2026, 12, 24),
        amountVnd: LedgerRepository.maxSafeMoneyVnd,
        category: 'Nhập hàng',
      );
      expect(
        (adapter.lastRequest!.data as Map<String, dynamic>)['amount_vnd'],
        LedgerRepository.maxSafeMoneyVnd,
      );

      await expectLater(
        repo.createManualExpense(
          date: DateTime(2026, 12, 24),
          amountVnd: LedgerRepository.maxSafeMoneyVnd + 1,
          category: 'Nhập hàng',
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.validationFailed,
          ),
        ),
      );

      await expectLater(
        repo.createManualExpense(
          date: DateTime(2026, 12, 24),
          amountVnd: 0,
          category: 'Nhập hàng',
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.validationFailed,
          ),
        ),
      );

      await expectLater(
        repo.createManualExpense(
          date: DateTime(2026, 12, 24),
          amountVnd: 100000,
          category: '   ',
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.validationFailed,
          ),
        ),
      );
    },
  );

  test(
    'createManualExpense xử lý 400 validationFailed và 409 PERIOD_LOCKED',
    () async {
      final (repo400, _) = _build(
        (_) => _json({
          'error': {'code': 'VALIDATION_FAILED', 'message': 'bad request'},
        }, status: 400),
      );
      await expectLater(
        repo400.createManualExpense(
          date: DateTime(2026, 12, 24),
          amountVnd: 200000,
          category: 'Nhập hàng',
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.validationFailed,
          ),
        ),
      );

      final (repo, _) = _build(
        (_) => _json({
          'error': {'code': 'PERIOD_LOCKED', 'message': 'locked'},
        }, status: 409),
      );

      await expectLater(
        repo.createManualExpense(
          date: DateTime(2026, 12, 24),
          amountVnd: 200000,
          category: 'Nhập hàng',
        ),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.periodLocked,
          ),
        ),
      );
    },
  );

  test(
    'createOcrExpense chặn số tiền <= 0 hoặc vượt 9007199254740991',
    () async {
      final (repo, _) = _build((_) => _json({'id': 'exp-ocr'}, status: 201));

      const zeroEntry = LedgerEntry(
        id: 'ocr-0',
        book: 'EXPENSE',
        entryDate: '2026-12-24',
        type: 'EXPENSE',
        amountVnd: 0,
        category: 'Khác',
      );
      const overLimitEntry = LedgerEntry(
        id: 'ocr-over',
        book: 'EXPENSE',
        entryDate: '2026-12-24',
        type: 'EXPENSE',
        amountVnd: LedgerRepository.maxSafeMoneyVnd + 1,
        category: 'Khác',
      );

      await expectLater(
        repo.createOcrExpense(zeroEntry),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.validationFailed,
          ),
        ),
      );
      await expectLater(
        repo.createOcrExpense(overLimitEntry),
        throwsA(
          isA<LedgerException>().having(
            (e) => e.kind,
            'kind',
            LedgerErrorKind.validationFailed,
          ),
        ),
      );
    },
  );
}
