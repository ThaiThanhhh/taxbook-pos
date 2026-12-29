import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:dt13_pos/features/tax/data/tax_params_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_params.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/providers/tax_provider.dart';
import 'package:dt13_pos/features/tax/presentation/tax_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/auth_fakes.dart';

void main() {
  testWidgets(
    'shows selected tax period, threshold progress, method comparison and sector rates',
    (tester) async {
      final from = DateTime(2026, 1, 1);
      final to = DateTime(2026, 12, 31);
      const revenuePage = LedgerPage(
        items: [
          LedgerEntry(
            id: 'service-revenue',
            book: 'REVENUE',
            entryDate: '2026-01-01',
            type: 'REVENUE',
            amountVnd: 2000000000,
            category: 'SERVICE',
          ),
        ],
        nextCursor: null,
      );
      const expensePage = LedgerPage(
        items: [
          LedgerEntry(
            id: 'service-expense',
            book: 'EXPENSE',
            entryDate: '2026-01-02',
            type: 'EXPENSE',
            amountVnd: 500000000,
            category: 'SERVICE',
          ),
        ],
        nextCursor: null,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
            taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
            remoteTaxPeriodsProvider.overrideWith((ref) async => const []),
            ledgerPageProvider(
              from: from,
              to: to,
              book: 'REVENUE',
            ).overrideWith((ref) async => revenuePage),
            ledgerPageProvider(
              from: from,
              to: to,
              book: 'EXPENSE',
            ).overrideWith((ref) async => expensePage),
          ],
          child: const MaterialApp(home: TaxScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cả năm 2026'), findsOneWidget);
      expect(find.text('Quý 1'), findsOneWidget);
      expect(find.text('Tạm tính, chưa xác minh'), findsOneWidget);
      expect(find.text('Đã vượt ngưỡng miễn thuế'), findsOneWidget);
      expect(find.text('Tổng số thuế tạm tính'), findsOneWidget);
      expect(find.textContaining('Phương pháp có lợi hơn'), findsOneWidget);
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.text('Chi tiết theo ngành nghề'), findsOneWidget);
      expect(find.text('Dịch vụ'), findsOneWidget);
      expect(find.text('Thuế suất: GTGT 5% • TNCN 2%'), findsOneWidget);
    },
  );

  testWidgets('shows offline estimate pill when using fallback params', (
    tester,
  ) async {
    final from = DateTime(2026, 1, 1);
    final to = DateTime(2026, 12, 31);
    const revenuePage = LedgerPage(
      items: [
        LedgerEntry(
          id: 'retail-revenue',
          book: 'REVENUE',
          entryDate: '2026-01-01',
          type: 'REVENUE',
          amountVnd: 850000000,
          category: 'GOODS_DISTRIBUTION',
        ),
      ],
      nextCursor: null,
    );
    const emptyExpensePage = LedgerPage(items: [], nextCursor: null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          taxParamsProvider.overrideWith(
            (ref) async => TaxParams.offlineFallback,
          ),
          remoteTaxPeriodsProvider.overrideWith((ref) async => const []),
          ledgerPageProvider(
            from: from,
            to: to,
            book: 'REVENUE',
          ).overrideWith((ref) async => revenuePage),
          ledgerPageProvider(
            from: from,
            to: to,
            book: 'EXPENSE',
          ).overrideWith((ref) async => emptyExpensePage),
        ],
        child: const MaterialApp(home: TaxScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ước tính offline'), findsOneWidget);
    expect(find.text('Sắp chạm ngưỡng chịu thuế'), findsOneWidget);
  });

  testWidgets('shows an empty state when the ledger has no data', (
    tester,
  ) async {
    final from = DateTime(2026, 1, 1);
    final to = DateTime(2026, 12, 31);
    const emptyPage = LedgerPage(items: [], nextCursor: null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
          splashMinDurationProvider.overrideWithValue(Duration.zero),
          taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
          remoteTaxPeriodsProvider.overrideWith((ref) async => const []),
          ledgerPageProvider(
            from: from,
            to: to,
            book: 'REVENUE',
          ).overrideWith((ref) async => emptyPage),
          ledgerPageProvider(
            from: from,
            to: to,
            book: 'EXPENSE',
          ).overrideWith((ref) async => emptyPage),
        ],
        child: const MaterialApp(home: TaxScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chưa có dữ liệu thuế'), findsOneWidget);
  });

  testWidgets(
    'shows server calculated tax period card when remote period is available',
    (tester) async {
      final from = DateTime(2026, 1, 1);
      final to = DateTime(2026, 12, 31);
      const emptyPage = LedgerPage(items: [], nextCursor: null);
      const period = TaxPeriodResult(
        id: 'period-2026',
        label: 'Năm 2026',
        startDate: '2026-01-01',
        endDate: '2026-12-31',
        revenueVnd: 2000000000,
        vatVnd: 100000000,
        pitVnd: 20000000,
        method: PitMethodApi.RATIO_REVENUE,
        status: 'DRAFT',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
            taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
            remoteTaxPeriodProvider((
              from: from,
              to: to,
            )).overrideWith((ref) async => period),
            ledgerPageProvider(
              from: from,
              to: to,
              book: 'REVENUE',
            ).overrideWith((ref) async => emptyPage),
            ledgerPageProvider(
              from: from,
              to: to,
              book: 'EXPENSE',
            ).overrideWith((ref) async => emptyPage),
          ],
          child: const MaterialApp(home: TaxScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đồng bộ từ máy chủ'), findsOneWidget);
      expect(find.text('Kỳ thuế trên máy chủ (Năm 2026)'), findsOneWidget);
      expect(find.text('120.000.000 ₫'), findsOneWidget);
      expect(find.text('Làm mới kỳ trên máy chủ'), findsOneWidget);
    },
  );
}
