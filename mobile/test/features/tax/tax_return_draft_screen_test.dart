import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/tax_return_draft_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTaxPeriodRepository implements TaxPeriodRepository {
  _FakeTaxPeriodRepository({
    required this.periods,
    this.draftAvailable = true,
    this.failConfirmAttempts = 0,
  });

  List<TaxPeriodResult> periods;
  bool draftAvailable;
  int failConfirmAttempts;
  final List<String?> confirmKeys = [];
  int draftChecks = 0;

  @override
  Future<List<TaxPeriodResult>> listTaxPeriods() async => periods;

  @override
  Future<bool> checkReturnDraftAvailable(String periodId) async {
    draftChecks++;
    return draftAvailable;
  }

  @override
  Future<TaxPeriodResult> confirmPeriod(
    String periodId, {
    String? idempotencyKey,
  }) async {
    confirmKeys.add(idempotencyKey);
    if (failConfirmAttempts > 0) {
      failConfirmAttempts--;
      throw const TaxPeriodRepositoryException(
        'Không có kết nối mạng; chưa thể chốt kỳ thuế.',
      );
    }
    final current = periods.firstWhere((p) => p.id == periodId);
    final confirmed = TaxPeriodResult(
      id: current.id,
      label: current.label,
      startDate: current.startDate,
      endDate: current.endDate,
      status: 'CONFIRMED',
      revenueVnd: current.revenueVnd,
      vatVnd: current.vatVnd,
      pitVnd: current.pitVnd,
      method: current.method,
    );
    periods = [confirmed];
    return confirmed;
  }

  @override
  Future<TaxPeriodResult> calculateTaxPeriod({
    required String periodId,
    PitMethodApi? pitMethod,
    String? idempotencyKey,
  }) async => periods.first;
}

class _LedgerAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'items': [
          {
            'id': 'exp-1',
            'book': 'EXPENSE',
            'entry_date': '2026-12-20',
            'type': 'EXPENSE',
            'amount_vnd': 300000,
          },
        ],
        'next_cursor': null,
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

LedgerRepository _createLedgerRepo() {
  const env = AppEnv(
    flavor: Flavor.dev,
    apiBaseUrl: 'http://localhost',
    enableHttpLog: false,
  );
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = _LedgerAdapter();
  return LedgerRepository(
    ApiClient(env: env, tokenStorage: InMemoryTokenStorage(), dio: dio),
  );
}

Widget _buildScreen(_FakeTaxPeriodRepository taxRepo) {
  return ProviderScope(
    overrides: [
      taxPeriodRepositoryProvider.overrideWithValue(taxRepo),
      ledgerRepositoryProvider.overrideWithValue(_createLedgerRepo()),
    ],
    child: const MaterialApp(home: TaxReturnDraftScreen()),
  );
}

void main() {
  const draftPeriod = TaxPeriodResult(
    id: 'tp-2026-q4',
    label: 'Q4/2026',
    startDate: '2026-10-01',
    endDate: '2026-12-31',
    status: 'DRAFT',
    revenueVnd: 120000000,
    vatVnd: 1200000,
    pitVnd: 600000,
  );

  testWidgets(
    'hiển thị kỳ thuế bản nháp, kiểm tra tờ khai nháp và chốt kỳ sau khi xác nhận hộp thoại',
    (tester) async {
      final repo = _FakeTaxPeriodRepository(periods: [draftPeriod]);

      await tester.pumpWidget(_buildScreen(repo));
      await tester.pumpAndSettle();

      expect(find.text('Tờ khai & Chốt kỳ'), findsOneWidget);
      expect(find.text('Kỳ thuế hiện tại · Q4/2026'), findsOneWidget);
      expect(find.text('Bản nháp'), findsOneWidget);
      expect(
        find.text('Chỉ để tham khảo, không thay thế tư vấn thuế.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Tải tờ khai nháp (PDF/XLSX)'));
      await tester.pumpAndSettle();
      expect(repo.draftChecks, 1);
      expect(
        find.text('Tờ khai nháp đã sẵn sàng trên máy chủ.'),
        findsOneWidget,
      );

      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Chốt kỳ thuế'));
      await tester.tap(find.text('Chốt kỳ thuế'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Sau khi chốt không sửa được số liệu kỳ này'),
        findsOneWidget,
      );

      // Hủy trong hộp thoại không gọi confirmPeriod.
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(repo.confirmKeys, isEmpty);

      // Xác nhận chốt kỳ.
      await tester.tap(find.text('Chốt kỳ thuế'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Chốt kỳ'));
      await tester.pumpAndSettle();

      expect(repo.confirmKeys, hasLength(1));
      expect(repo.confirmKeys.single, isNotEmpty);
      expect(find.text('Đã chốt kỳ thuế Q4/2026.'), findsOneWidget);
      expect(find.text('Đã chốt'), findsOneWidget);
      expect(find.text('Chốt kỳ thuế'), findsNothing);
    },
  );

  testWidgets('thử lại chốt kỳ sau lỗi giữ nguyên Idempotency-Key cũ', (
    tester,
  ) async {
    final repo = _FakeTaxPeriodRepository(
      periods: [draftPeriod],
      failConfirmAttempts: 1,
    );

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Chốt kỳ thuế'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Chốt kỳ'));
    await tester.pumpAndSettle();

    expect(
      find.text('Không có kết nối mạng; chưa thể chốt kỳ thuế.'),
      findsOneWidget,
    );

    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold)),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Chốt kỳ thuế'));
    await tester.tap(find.text('Chốt kỳ thuế'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Chốt kỳ'));
    await tester.pumpAndSettle();

    expect(repo.confirmKeys, hasLength(2));
    expect(repo.confirmKeys[0], isNotNull);
    expect(repo.confirmKeys[1], repo.confirmKeys[0]);
  });

  testWidgets('báo khi chưa tải được tờ khai nháp (ngoại tuyến / chưa có tệp)', (
    tester,
  ) async {
    final repo = _FakeTaxPeriodRepository(
      periods: [draftPeriod],
      draftAvailable: false,
    );

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tải tờ khai nháp (PDF/XLSX)'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Chưa thể tải tờ khai nháp; có thể đang ngoại tuyến hoặc chưa có tệp.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('hiển thị trạng thái chưa có kỳ thuế khi danh sách rỗng', (
    tester,
  ) async {
    final repo = _FakeTaxPeriodRepository(periods: const []);

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    expect(find.text('Chưa có dữ liệu kỳ thuế'), findsOneWidget);
    expect(find.text('Chốt kỳ thuế'), findsNothing);
  });
}
