import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/expense_tax_details.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:dt13_pos/features/ledger/presentation/ledger_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _PaginatingLedgerRepository extends LedgerRepository {
  _PaginatingLedgerRepository(super._api);

  final List<String?> receivedCursors = [];
  final List<String?> receivedSearches = [];
  final List<({String expenseId, ExpenseTaxDetails details})> updatedDetails =
      [];

  @override
  Future<LedgerPage> getLedgerPage({
    String? book,
    DateTime? from,
    DateTime? to,
    String? type,
    String? search,
    String? cursor,
    int limit = LedgerRepository.pageSize,
  }) async {
    receivedCursors.add(cursor);
    receivedSearches.add(search);
    if (book == 'EXPENSE') {
      return const LedgerPage(
        items: [
          LedgerEntry(
            id: 'exp-entry-1',
            book: 'EXPENSE',
            entryDate: '2026-11-05',
            type: 'EXPENSE',
            amountVnd: 350000,
            refType: 'EXPENSE',
            refId: 'exp-uuid-1',
            category: 'Tiền điện',
          ),
        ],
      );
    }
    if (cursor == 'cursor-page-2') {
      return const LedgerPage(
        items: [
          LedgerEntry(
            id: '2',
            book: 'REVENUE',
            entryDate: '2026-11-05',
            type: 'REVENUE',
            amountVnd: 45000,
            refType: 'SALE',
            refId: 'sale-2',
            note: 'Đơn trang 2',
          ),
        ],
      );
    }
    return const LedgerPage(
      items: [
        LedgerEntry(
          id: '1',
          book: 'REVENUE',
          entryDate: '2026-11-05',
          type: 'REVENUE',
          amountVnd: 90000,
          refType: 'SALE',
          refId: 'sale-1',
          note: 'Đơn trang 1',
        ),
      ],
      nextCursor: 'cursor-page-2',
    );
  }

  @override
  Future<void> updateExpenseTaxDetails({
    required String expenseId,
    required ExpenseTaxDetails details,
    String? idempotencyKey,
  }) async {
    updatedDetails.add((expenseId: expenseId, details: details));
  }
}

void main() {
  final testDate = DateTime(2026, 11, 5);

  Widget createWidgetUnderTest(dynamic overrideItem) {
    return ProviderScope(
      retry: (count, error) => null,
      overrides: [overrideItem].cast(),
      child: MaterialApp(home: LedgerScreen(initialDate: testDate)),
    );
  }

  testWidgets('Hiển thị danh sách ghi chép sổ doanh thu', (tester) async {
    const page = LedgerPage(
      items: [
        LedgerEntry(
          id: '1',
          book: 'REVENUE',
          entryDate: '2026-11-05',
          type: 'REVENUE',
          amountVnd: 90000,
          refType: 'SALE',
          refId: 'sale-1',
          category: 'SERVICE',
        ),
      ],
      nextCursor: null,
    );

    await tester.pumpWidget(
      createWidgetUnderTest(
        ledgerPageProvider(
          from: testDate,
          to: testDate,
          book: 'REVENUE',
        ).overrideWith((ref) async => page),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sổ thu chi'), findsNWidgets(2));
    expect(find.text('Bán hàng'), findsOneWidget);
    expect(find.text('Ghi tăng'), findsOneWidget);
    expect(find.text('Chênh lệch'), findsOneWidget);
    expect(find.text('90.000 ₫'), findsNWidgets(3));
  });

  testWidgets('Hiển thị nhãn Hủy đơn khi refType là SALE_REVERSAL', (
    tester,
  ) async {
    const page = LedgerPage(
      items: [
        LedgerEntry(
          id: '2',
          book: 'REVENUE',
          entryDate: '2026-11-05',
          type: 'REVENUE',
          amountVnd: -90000,
          refType: 'SALE_REVERSAL',
          refId: 'sale-1',
          note: 'Khách đổi ý',
        ),
      ],
      nextCursor: null,
    );

    await tester.pumpWidget(
      createWidgetUnderTest(
        ledgerPageProvider(
          from: testDate,
          to: testDate,
          book: 'REVENUE',
        ).overrideWith((ref) async => page),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Hủy đơn'), findsNWidgets(2));
    expect(find.text('Ghi giảm'), findsOneWidget);
    expect(find.text('Chênh lệch'), findsOneWidget);
    expect(find.text('-90.000 ₫'), findsNWidgets(3));
  });

  testWidgets('Hiển thị EmptyState khi sổ rỗng', (tester) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        ledgerPageProvider(
          from: testDate,
          to: testDate,
          book: 'REVENUE',
        ).overrideWith(
          (ref) async => const LedgerPage(items: [], nextCursor: null),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EmptyState), findsOneWidget);
  });

  testWidgets('Hiển thị thông báo lỗi khi có exception', (tester) async {
    await tester.pumpWidget(
      createWidgetUnderTest(
        ledgerPageProvider(
          from: testDate,
          to: testDate,
          book: 'REVENUE',
        ).overrideWith(
          (ref) => Future<LedgerPage>.error(
            const LedgerException(
              'Cần kết nối mạng để xem sổ thu chi.',
              kind: LedgerErrorKind.offline,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.text('Cần kết nối mạng để xem sổ thu chi.'), findsOneWidget);
  });

  testWidgets('Bấm Tải thêm gửi next_cursor và nối giao dịch trang tiếp theo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
    addTearDown(() => dio.close(force: true));
    final repo = _PaginatingLedgerRepository(
      ApiClient(
        env: const AppEnv(
          flavor: Flavor.dev,
          apiBaseUrl: 'http://localhost',
          enableHttpLog: false,
        ),
        tokenStorage: InMemoryTokenStorage(),
        dio: dio,
      ),
    );

    await tester.pumpWidget(
      createWidgetUnderTest(ledgerRepositoryProvider.overrideWithValue(repo)),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 bút toán'), findsOneWidget);
    expect(find.text('90.000 ₫'), findsNWidgets(3));
    expect(find.text('Tải thêm'), findsOneWidget);

    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tải thêm'));
    await tester.pumpAndSettle();

    expect(repo.receivedCursors, [null, 'cursor-page-2']);
    expect(find.text('2 bút toán'), findsOneWidget);
    expect(find.text('45.000 ₫'), findsOneWidget);
    expect(find.text('135.000 ₫'), findsNWidgets(2));
    expect(find.text('Tải thêm'), findsNothing);
  });

  testWidgets(
    'tìm kiếm sổ gửi query search và khoản chi mở form bổ sung chứng từ',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
      addTearDown(() => dio.close(force: true));
      final repo = _PaginatingLedgerRepository(
        ApiClient(
          env: const AppEnv(
            flavor: Flavor.dev,
            apiBaseUrl: 'http://localhost',
            enableHttpLog: false,
          ),
          tokenStorage: InMemoryTokenStorage(),
          dio: dio,
        ),
      );

      await tester.pumpWidget(
        createWidgetUnderTest(ledgerRepositoryProvider.overrideWithValue(repo)),
      );
      await tester.pumpAndSettle();

      // Tìm kiếm sổ thu chi
      await tester.enterText(find.byType(TextField).first, 'điện');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(repo.receivedSearches.last, 'điện');

      // Chuyển sang Sổ chi phí và bấm Bổ sung chứng từ
      await tester.tap(find.text('Sổ chi phí'));
      await tester.pumpAndSettle();
      expect(find.text('Bổ sung chứng từ'), findsOneWidget);

      await tester.tap(find.text('Bổ sung chứng từ'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Số hóa đơn / Chứng từ'),
        'HD-DIEN-01',
      );
      await tester.tap(find.text('Lưu chứng từ chi phí'));
      await tester.pumpAndSettle();

      expect(repo.updatedDetails, hasLength(1));
      expect(repo.updatedDetails.single.expenseId, 'exp-uuid-1');
      expect(repo.updatedDetails.single.details.documentNumber, 'HD-DIEN-01');
    },
  );

  testWidgets(
    'tab Tất cả không cộng đúp bút toán đối ứng Sổ tiền mặt/Ngân hàng vào tổng thu chi',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (count, error) => null,
          overrides: [
            ledgerPageProvider(
              from: testDate,
              to: testDate,
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: testDate,
              to: testDate,
              book: null,
            ).overrideWith(
              (ref) async => const LedgerPage(
                items: [
                  LedgerEntry(
                    id: 'exp-1',
                    book: 'EXPENSE',
                    entryDate: '2026-11-05',
                    type: 'EXPENSE',
                    amountVnd: 355000,
                    refType: 'EXPENSE',
                    refId: 'exp-ref-1',
                    category: 'Nhập hàng',
                  ),
                  LedgerEntry(
                    id: 'cash-out-1',
                    book: 'CASH',
                    entryDate: '2026-11-05',
                    type: 'CASH',
                    amountVnd: -355000,
                    refType: 'EXPENSE',
                    refId: 'exp-ref-1',
                  ),
                  LedgerEntry(
                    id: 'rev-1',
                    book: 'REVENUE',
                    entryDate: '2026-11-05',
                    type: 'REVENUE',
                    amountVnd: 500000,
                    refType: 'SALE',
                    refId: 'sale-1',
                  ),
                  LedgerEntry(
                    id: 'cash-in-1',
                    book: 'CASH',
                    entryDate: '2026-11-05',
                    type: 'CASH',
                    amountVnd: 500000,
                    refType: 'SALE',
                    refId: 'sale-1',
                  ),
                ],
                nextCursor: null,
              ),
            ),
          ],
          child: MaterialApp(home: LedgerScreen(initialDate: testDate)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Tất cả sổ'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Tất cả sổ'));
      await tester.pumpAndSettle();

      // Tổng ghi tăng 500k (không bị thành 1tr), ghi giảm -355k (không bị -710k), chênh lệch 145k.
      expect(find.text('1.000.000 ₫'), findsNothing);
      expect(find.text('-710.000 ₫'), findsNothing);
      expect(find.text('290.000 ₫'), findsNothing);
      expect(find.text('145.000 ₫'), findsOneWidget);
    },
  );

  test(
    'isOcrServiceUnavailableError nhận diện 502/503/504, timeout và lỗi mạng để fallback nhập tay (UC-10)',
    () {
      DioException statusError(int status) {
        final req = RequestOptions(path: '/ai/expense-ocr');
        return DioException(
          requestOptions: req,
          response: Response<void>(requestOptions: req, statusCode: status),
          type: DioExceptionType.badResponse,
        );
      }

      expect(isOcrServiceUnavailableError(statusError(503)), isTrue);
      expect(isOcrServiceUnavailableError(statusError(502)), isTrue);
      expect(isOcrServiceUnavailableError(statusError(504)), isTrue);
      expect(isOcrServiceUnavailableError(TimeoutException('timeout')), isTrue);
      expect(
        isOcrServiceUnavailableError(
          DioException(
            requestOptions: RequestOptions(path: '/ai/expense-ocr'),
            type: DioExceptionType.connectionError,
          ),
        ),
        isTrue,
      );
      expect(isOcrServiceUnavailableError(statusError(422)), isFalse);
      expect(isOcrServiceUnavailableError(statusError(401)), isFalse);
    },
  );
}
