import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:dt13_pos/features/ledger/presentation/ledger_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _PaginatingLedgerRepository extends LedgerRepository {
  _PaginatingLedgerRepository(super._api);

  final List<String?> receivedCursors = [];

  @override
  Future<LedgerPage> getLedgerPage({
    String? book,
    DateTime? from,
    DateTime? to,
    String? cursor,
    int limit = LedgerRepository.pageSize,
  }) async {
    receivedCursors.add(cursor);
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
      hasMore: false,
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
      hasMore: false,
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
          (ref) async => const LedgerPage(items: [], hasMore: false),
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

    await tester.ensureVisible(find.text('Tải thêm'));
    await tester.tap(find.text('Tải thêm'));
    await tester.pumpAndSettle();

    expect(repo.receivedCursors, [null, 'cursor-page-2']);
    expect(find.text('2 bút toán'), findsOneWidget);
    expect(find.text('45.000 ₫'), findsOneWidget);
    expect(find.text('135.000 ₫'), findsNWidgets(2));
    expect(find.text('Tải thêm'), findsNothing);
  });
}
