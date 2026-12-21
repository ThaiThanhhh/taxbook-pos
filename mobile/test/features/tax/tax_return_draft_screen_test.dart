import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/tax_return_draft_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('draft screen does not offer unapproved official confirmation', (
    tester,
  ) async {
    final period = TaxPeriodResult(
      id: 'period-q4',
      label: '2026-Q4',
      startDate: '2026-10-01',
      endDate: '2026-12-31',
      status: 'DRAFT',
      revenueVnd: 1000000,
    );
    final expensePage = LedgerPage(items: const [], nextCursor: null);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          remoteTaxPeriodsProvider.overrideWith((ref) async => [period]),
          ledgerPageProvider(
            from: DateTime(2026, 10, 1),
            to: DateTime(2026, 12, 31),
            book: 'EXPENSE',
          ).overrideWith((ref) async => expensePage),
        ],
        child: const MaterialApp(home: TaxReturnDraftScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Chốt kỳ chính thức đang tắt vì quy tắc thuế chưa được BA phê duyệt. Kỳ này chỉ được xem ở chế độ bản nháp.'),
      findsOneWidget,
    );
    final confirmButton = tester.widget<PrimaryButton>(
      find.widgetWithText(PrimaryButton, 'Chốt kỳ (chờ BA phê duyệt)'),
    );
    expect(confirmButton.onPressed, isNull);
    expect(find.text('Kiểm tra tờ khai nháp PDF'), findsOneWidget);
  });
}
