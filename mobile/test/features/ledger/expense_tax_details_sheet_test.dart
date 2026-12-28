import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/expense_tax_details.dart';
import 'package:dt13_pos/features/ledger/presentation/widgets/expense_tax_details_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingLedgerRepository extends LedgerRepository {
  _RecordingLedgerRepository({this.failAttempts = 0})
    : super(
        ApiClient(
          env: const AppEnv(
            flavor: Flavor.dev,
            apiBaseUrl: 'http://localhost',
            enableHttpLog: false,
          ),
          tokenStorage: InMemoryTokenStorage(),
        ),
      );

  int failAttempts;
  final List<({String expenseId, ExpenseTaxDetails details, String? key})>
  calls = [];

  @override
  Future<void> updateExpenseTaxDetails({
    required String expenseId,
    required ExpenseTaxDetails details,
    String? idempotencyKey,
  }) async {
    calls.add((expenseId: expenseId, details: details, key: idempotencyKey));
    if (failAttempts > 0) {
      failAttempts--;
      throw const LedgerException(
        'Cần kết nối mạng để cập nhật chứng từ chi phí.',
        kind: LedgerErrorKind.offline,
      );
    }
  }
}

void main() {
  testWidgets(
    'retry giữ nguyên Idempotency-Key khi payload không đổi và đổi key khi sửa số hóa đơn',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _RecordingLedgerRepository(failAttempts: 2);
      bool? sheetResult;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [ledgerRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      sheetResult = await ExpenseTaxDetailsSheet.show(
                        context,
                        expenseId: 'exp-123',
                        expenseTitle: 'Thiếu chứng từ',
                        amountVnd: 500000,
                      );
                    },
                    child: const Text('Mở form'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Mở form'));
      await tester.pumpAndSettle();

      // Khi chọn Hóa đơn mà để trống cả số chứng từ lẫn link ảnh thì chặn trước khi gọi API.
      await tester.tap(find.text('Lưu chứng từ chi phí'));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(
        find.textContaining('cần nhập số chứng từ hoặc đường dẫn ảnh'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Số hóa đơn / Chứng từ'),
        'HD-001',
      );
      await tester.tap(find.text('Lưu chứng từ chi phí'));
      await tester.pumpAndSettle();

      // Lần 1 lỗi mạng -> retry lần 2 giữ nguyên Idempotency-Key.
      expect(
        find.text('Cần kết nối mạng để cập nhật chứng từ chi phí.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Lưu chứng từ chi phí'));
      await tester.pumpAndSettle();

      expect(repo.calls, hasLength(2));
      expect(repo.calls[0].key, isNotNull);
      expect(repo.calls[1].key, repo.calls[0].key);

      // Đổi số hóa đơn -> sinh Idempotency-Key mới và lưu thành công.
      await tester.enterText(
        find.widgetWithText(TextField, 'Số hóa đơn / Chứng từ'),
        'HD-002',
      );
      await tester.tap(find.text('Lưu chứng từ chi phí'));
      await tester.pumpAndSettle();

      expect(repo.calls, hasLength(3));
      expect(repo.calls[2].key, isNot(repo.calls[0].key));
      expect(repo.calls[2].details.documentNumber, 'HD-002');
      expect(sheetResult, isTrue);
    },
  );
}
