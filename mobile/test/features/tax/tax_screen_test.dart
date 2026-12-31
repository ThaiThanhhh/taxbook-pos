import 'dart:typed_data';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/expense_tax_details.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:dt13_pos/features/tax/data/tax_params_repository.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_params.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/tax_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/auth_fakes.dart';

class _FakeTaxPeriodRepository implements TaxPeriodRepository {
  _FakeTaxPeriodRepository({required this.periods, this.onCalculate});

  List<TaxPeriodResult> periods;
  Future<TaxDemoCalculationResult> Function(
    String periodId,
    SandboxPitMethod pitMethod,
  )?
  onCalculate;

  final List<({String periodId, SandboxPitMethod pitMethod})> calculateCalls =
      [];
  final List<({String periodId, SandboxPitMethod pitMethod, String? key})>
  confirmCalls = [];

  @override
  Future<List<TaxPeriodResult>> listTaxPeriods() async => periods;

  @override
  Future<TaxDemoCalculationResult> calculateDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? idempotencyKey,
  }) async {
    calculateCalls.add((periodId: periodId, pitMethod: pitMethod));
    if (onCalculate != null) {
      return onCalculate!(periodId, pitMethod);
    }
    return _multiSectorDemoResult(periodId: periodId, pitMethod: pitMethod);
  }

  @override
  Future<TaxDemoCalculationResult> confirmDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? sourceRevision,
    bool acceptExcludedExpenses = false,
    String? idempotencyKey,
  }) async {
    confirmCalls.add((
      periodId: periodId,
      pitMethod: pitMethod,
      key: idempotencyKey,
    ));
    return _multiSectorDemoResult(
      periodId: periodId,
      pitMethod: pitMethod,
      confirmed: true,
    );
  }

  @override
  Future<TaxPriorDeclarationResult> importPriorDeclaration(
    TaxPriorDeclarationInput input, {
    String? idempotencyKey,
  }) async => const TaxPriorDeclarationResult(
    id: 'prior-1',
    periodLabel: '2026-Q1',
    startDate: '2026-01-01',
    endDate: '2026-03-31',
    createdAt: '2026-12-29T00:00:00Z',
  );

  @override
  Future<bool> checkReturnDraftAvailable(
    String periodId, {
    SandboxPitMethod? pitMethod,
  }) async => true;

  @override
  Future<Uint8List?> downloadReturnDraftPdf(
    String periodId, {
    SandboxPitMethod? pitMethod,
  }) async => Uint8List.fromList(const [0x25, 0x50, 0x44, 0x46]);
}

class _FakeExpenseTaxLedgerRepo extends LedgerRepository {
  _FakeExpenseTaxLedgerRepo()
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

  final List<({String expenseId, ExpenseTaxDetails details})> updated = [];

  @override
  Future<void> updateExpenseTaxDetails({
    required String expenseId,
    required ExpenseTaxDetails details,
    String? idempotencyKey,
  }) async {
    updated.add((expenseId: expenseId, details: details));
  }
}

TaxDemoCalculationResult _multiSectorDemoResult({
  String periodId = 'period-q4',
  SandboxPitMethod pitMethod = SandboxPitMethod.RATIO,
  bool confirmed = false,
  TaxExpenseReview? expenseReview,
}) {
  return TaxDemoCalculationResult(
    periodId: periodId,
    status: confirmed ? 'DEMO_CONFIRMED' : 'DRAFT_PREVIEW',
    official: false,
    confirmed: confirmed,
    sourceRevision: '99',
    expenseReview: expenseReview,
    calculation: TaxDraftCalculation(
      parameterVersion: '2026.3-draft',
      status: 'DRAFT_UNVERIFIED',
      official: false,
      bracketCode: 'B1',
      pitMethod: pitMethod.name,
      revenueYtdVnd: 1500000000,
      eligibleExpenseYtdVnd: 0,
      vatPeriodVnd: 51000000,
      vatYtdVnd: 51000000,
      pitYtdVnd: 2500000,
      previouslyDeclaredVatVnd: 0,
      previouslyDeclaredPitVnd: 0,
      vatDueVnd: 51000000,
      pitDueVnd: 2500000,
      activityLines: const [
        TaxSectorCalculation(
          industryGroup: 'SERVICE',
          periodRevenueVnd: 900000000,
          revenueYtdVnd: 900000000,
          eligibleExpenseYtdVnd: 0,
          allocatedThresholdVnd: 900000000,
          vatPeriodVnd: 45000000,
          vatYtdVnd: 45000000,
          pitYtdVnd: 0,
        ),
        TaxSectorCalculation(
          industryGroup: 'GOODS_DISTRIBUTION',
          periodRevenueVnd: 600000000,
          revenueYtdVnd: 600000000,
          eligibleExpenseYtdVnd: 0,
          allocatedThresholdVnd: 100000000,
          vatPeriodVnd: 6000000,
          vatYtdVnd: 6000000,
          pitYtdVnd: 2500000,
        ),
      ],
    ),
  );
}

void main() {
  const q3Period = TaxPeriodResult(
    id: 'period-q3',
    label: '2026-Q3',
    startDate: '2026-07-01',
    endDate: '2026-09-30',
    status: 'DRAFT',
    revenueVnd: 600000000,
  );
  const q4Period = TaxPeriodResult(
    id: 'period-q4',
    label: '2026-Q4',
    startDate: '2026-10-01',
    endDate: '2026-12-31',
    status: 'DRAFT',
    revenueVnd: 1500000000,
  );

  testWidgets(
    'mặc định chọn Quý hiện hành, lấy số hộ nhiều ngành từ backend (51tr GTGT + 2,5tr TNCN) và hiện nhãn bắt buộc',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _FakeTaxPeriodRepository(
        periods: [q3Period, q4Period],
        onCalculate: (periodId, pitMethod) async => _multiSectorDemoResult(
          periodId: periodId,
          pitMethod: pitMethod,
          expenseReview: const TaxExpenseReview(
            excludedExpenses: [
              TaxExcludedExpense(
                id: 'exp-1',
                reason: 'MISSING_DOCUMENT',
                needsInformation: true,
                amountVnd: 400000,
              ),
            ],
            excludedExpenseTotalVnd: 400000,
            needsInformationCount: 1,
            warnings: [],
          ),
        ),
      );

      final ledgerRepo = _FakeExpenseTaxLedgerRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
            taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            ledgerRepositoryProvider.overrideWithValue(ledgerRepo),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'EXPENSE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
          ],
          child: MaterialApp(
            home: TaxScreen(initialDate: DateTime(2026, 12, 29)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Mặc định gọi đúng Quý 4 (không gọi Cả năm).
      expect(repo.calculateCalls, hasLength(1));
      expect(repo.calculateCalls.single.periodId, 'period-q4');
      expect(repo.calculateCalls.single.pitMethod, SandboxPitMethod.RATIO);

      // Hiện đầy đủ nhãn bắt buộc.
      expect(find.text('Tạm tính, chưa xác minh'), findsOneWidget);
      expect(find.text(kTaxDemoDisclaimer), findsOneWidget);

      // Hiện đúng số 51tr GTGT, 2,5tr TNCN, tổng 53,5tr từ Backend.
      expect(find.text('Thuế phải nộp kỳ 2026-Q4'), findsOneWidget);
      expect(find.text('51.000.000 ₫'), findsOneWidget);
      expect(find.text('2.500.000 ₫'), findsOneWidget);
      expect(find.text('53.500.000 ₫'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -650));
      await tester.pumpAndSettle();
      expect(find.text('Rà soát chứng từ chi phí'), findsOneWidget);
      expect(find.text('Bổ sung chứng từ'), findsOneWidget);
      expect(find.text('Chi tiết theo nhóm ngành'), findsOneWidget);

      // Mở BottomSheet bổ sung chứng từ ngay từ thẻ rà soát chi phí.
      await tester.ensureVisible(find.text('Bổ sung chứng từ'));
      await tester.tap(find.text('Bổ sung chứng từ'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Số hóa đơn / Chứng từ'),
        'HD-2026-999',
      );
      await tester.tap(find.text('Lưu chứng từ chi phí'));
      await tester.pumpAndSettle();

      expect(ledgerRepo.updated, hasLength(1));
      expect(ledgerRepo.updated.single.expenseId, 'exp-1');
      expect(ledgerRepo.updated.single.details.documentNumber, 'HD-2026-999');
      expect(repo.calculateCalls.length, greaterThanOrEqualTo(2));
    },
  );

  testWidgets(
    'hiển thị lỗi 409 TAX_INPUT_UNAVAILABLE kèm tên quý thiếu và chuyển nhanh sang quý đó để chốt',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _FakeTaxPeriodRepository(
        periods: [q3Period, q4Period],
        onCalculate: (periodId, pitMethod) async {
          if (periodId == 'period-q4') {
            throw const TaxPeriodRepositoryException(
              'Cần chốt kỳ trước (2026-Q3) trước khi tính thuế kỳ này.',
              statusCode: 409,
              errorCode: 'TAX_INPUT_UNAVAILABLE',
              missingPeriodLabels: ['2026-Q3'],
            );
          }
          return _multiSectorDemoResult(
            periodId: periodId,
            pitMethod: pitMethod,
          );
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
            taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'EXPENSE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 7, 1),
              to: DateTime(2026, 9, 30),
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 7, 1),
              to: DateTime(2026, 9, 30),
              book: 'EXPENSE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
          ],
          child: MaterialApp(
            home: TaxScreen(initialDate: DateTime(2026, 12, 29)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kỳ chưa chốt: 2026-Q3'), findsOneWidget);
      expect(find.text('Chuyển sang kỳ 2026-Q3'), findsOneWidget);

      await tester.tap(find.text('Chuyển sang kỳ 2026-Q3'));
      await tester.pumpAndSettle();

      expect(find.text('Thuế phải nộp kỳ 2026-Q3'), findsOneWidget);
      expect(repo.calculateCalls.last.periodId, 'period-q3');
    },
  );

  testWidgets('hiện ước tính offline khi không có kỳ trên máy chủ', (
    tester,
  ) async {
    final from = DateTime(2026, 10, 1);
    final to = DateTime(2026, 12, 31);
    const revenuePage = LedgerPage(
      items: [
        LedgerEntry(
          id: 'retail-revenue',
          book: 'REVENUE',
          entryDate: '2026-10-01',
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
        child: MaterialApp(
          home: TaxScreen(initialDate: DateTime(2026, 12, 29)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ước tính ngoại tuyến'), findsOneWidget);
    expect(find.text(kTaxDemoDisclaimer), findsOneWidget);
    expect(find.text('Sắp chạm ngưỡng chịu thuế'), findsOneWidget);
  });

  testWidgets(
    'hiện trạng thái trống khi sổ thu chi và máy chủ đều không có dữ liệu',
    (tester) async {
      final from = DateTime(2026, 10, 1);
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
          child: MaterialApp(
            home: TaxScreen(initialDate: DateTime(2026, 12, 29)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Chưa có dữ liệu thuế'), findsOneWidget);
    },
  );

  testWidgets(
    'hiển thị nhãn tiếng Việt cho mã lý do Backend #92, ẩn nút chốt ở quý B0 và hỗ trợ kỳ tháng',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const monthlyPeriod = TaxPeriodResult(
        id: 'period-m11',
        label: '2026-11',
        startDate: '2026-11-01',
        endDate: '2026-11-30',
        status: 'DRAFT',
        revenueVnd: 600000000,
      );
      final repo = _FakeTaxPeriodRepository(
        periods: [q4Period, monthlyPeriod],
        onCalculate: (periodId, pitMethod) async => TaxDemoCalculationResult(
          periodId: periodId,
          status: 'DRAFT_PREVIEW',
          official: false,
          expenseReview: const TaxExpenseReview(
            excludedExpenses: [
              TaxExcludedExpense(
                id: 'exp-doc',
                reason: 'MISSING_DOCUMENTATION',
                needsInformation: false,
                amountVnd: 300000,
              ),
              TaxExcludedExpense(
                id: 'exp-cash',
                reason: 'CASH_AT_OR_ABOVE_NON_CASH_THRESHOLD',
                needsInformation: false,
                amountVnd: 6000000,
              ),
            ],
            excludedExpenseTotalVnd: 6300000,
            needsInformationCount: 0,
            warnings: [],
          ),
          calculation: const TaxDraftCalculation(
            parameterVersion: '2026.3-draft',
            status: 'DRAFT_UNVERIFIED',
            official: false,
            bracketCode: 'B0',
            pitMethod: 'NONE',
            revenueYtdVnd: 600000000,
            eligibleExpenseYtdVnd: 0,
            pitYtdVnd: 0,
            previouslyDeclaredVatVnd: 0,
            previouslyDeclaredPitVnd: 0,
            vatDueVnd: 0,
            pitDueVnd: 0,
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
            taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'EXPENSE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
          ],
          child: MaterialApp(
            home: TaxScreen(initialDate: DateTime(2026, 12, 29)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Quý B0 <= 1 tỷ ẩn nút Chốt kỳ tạm tính và hiện hướng dẫn kê khai theo năm.
      expect(find.text('Chốt kỳ tạm tính'), findsNothing);
      expect(
        find.textContaining('kê khai theo năm, không chốt lẻ từng quý'),
        findsOneWidget,
      );

      // Hiện chip kỳ tháng từ máy chủ (hộ >50 tỷ).
      expect(find.text('2026-11'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('Thiếu hóa đơn / chứng từ hợp lệ'), findsOneWidget);
      expect(find.text('Chi tiền mặt từ 5 triệu đồng trở lên'), findsOneWidget);
    },
  );

  testWidgets(
    'mở lại kỳ DEMO_CONFIRMED TV-17 hiện đúng VAT kỳ 8tr, không bịa 0 cho chi phí và số đã khai',
    (tester) async {
      final repo = _FakeTaxPeriodRepository(
        periods: const [
          TaxPeriodResult(
            id: 'period-tv17-q4',
            label: '2026-Q4',
            startDate: '2026-10-01',
            endDate: '2026-12-31',
            status: 'DRAFT',
            confirmationStatus: 'DEMO_CONFIRMED',
            revenueVnd: 800000000,
            ytdRevenueVnd: 1600000000,
            vatVnd: 8000000,
            pitVnd: 2000000,
            pitMethod: 'RATIO',
            parameterVersion: '2026.3-draft',
            paramStatus: 'DRAFT_UNVERIFIED',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
            taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'EXPENSE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
          ],
          child: MaterialApp(
            home: TaxScreen(initialDate: DateTime(2026, 12, 29)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.calculateCalls, isEmpty);
      expect(find.text('Đã chốt tạm'), findsOneWidget);
      expect(find.text('8.000.000 ₫'), findsOneWidget);
      expect(find.text('2.000.000 ₫'), findsOneWidget);
      expect(find.text('10.000.000 ₫'), findsOneWidget);
      expect(find.text('GTGT đã kê khai kỳ trước'), findsNothing);
      expect(find.text('TNCN đã kê khai kỳ trước'), findsNothing);

      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text('Doanh thu lũy kế năm'), findsOneWidget);
      expect(find.text('1.600.000.000 ₫'), findsOneWidget);
      expect(find.text('Chi phí hợp lệ lũy kế'), findsNothing);
    },
  );

  testWidgets(
    'M-70 hiện "Chưa có dữ liệu" ở tổng thuế khi có GTGT 8tr nhưng thiếu TNCN, và giữ 0 ₫ khi API trả 0 thật',
    (tester) async {
      final repo = _FakeTaxPeriodRepository(
        periods: const [
          TaxPeriodResult(
            id: 'period-partial-q4',
            label: '2026-Q4',
            startDate: '2026-10-01',
            endDate: '2026-12-31',
            status: 'DRAFT',
            confirmationStatus: 'DEMO_CONFIRMED',
            ytdRevenueVnd: 1600000000,
            vatVnd: 8000000,
            pitVnd: null,
            pitMethod: 'RATIO',
            parameterVersion: '2026.3-draft',
            paramStatus: 'DRAFT_UNVERIFIED',
          ),
          TaxPeriodResult(
            id: 'period-zero-q3',
            label: '2026-Q3',
            startDate: '2026-07-01',
            endDate: '2026-09-30',
            status: 'DRAFT',
            confirmationStatus: 'DEMO_CONFIRMED',
            ytdRevenueVnd: 500000000,
            vatVnd: 0,
            pitVnd: 0,
            pitMethod: 'NONE',
            parameterVersion: '2026.3-draft',
            paramStatus: 'DRAFT_UNVERIFIED',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionStoreProvider.overrideWithValue(MemorySessionStore()),
            splashMinDurationProvider.overrideWithValue(Duration.zero),
            taxParamsProvider.overrideWith((ref) async => TaxParams.defaults),
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 10, 1),
              to: DateTime(2026, 12, 31),
              book: 'EXPENSE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 7, 1),
              to: DateTime(2026, 9, 30),
              book: 'REVENUE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
            ledgerPageProvider(
              from: DateTime(2026, 7, 1),
              to: DateTime(2026, 9, 30),
              book: 'EXPENSE',
            ).overrideWith(
              (ref) async => const LedgerPage(items: [], nextCursor: null),
            ),
          ],
          child: MaterialApp(
            home: TaxScreen(initialDate: DateTime(2026, 12, 29)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 8.000.000 ₫ chỉ xuất hiện 1 lần ở dòng GTGT, KHÔNG bị ghi thành tổng thuế.
      expect(find.text('8.000.000 ₫'), findsOneWidget);
      expect(find.text('Chưa có dữ liệu'), findsOneWidget);

      // Chuyển sang kỳ 2026-Q3 có VAT=0 & PIT=0 thật -> giữ 0 ₫ ở cả 3 dòng.
      await tester.tap(find.text('2026-Q3 ✓'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có dữ liệu'), findsNothing);
      expect(find.text('0 ₫'), findsNWidgets(3));
    },
  );
}
