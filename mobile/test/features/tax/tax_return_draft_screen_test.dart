import 'dart:typed_data';

import 'package:dt13_pos/core/widgets/device_file_exporter.dart';
import 'package:dt13_pos/features/tax/data/prior_declaration_history_store.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/tax_return_draft_screen.dart';
import 'package:dt13_pos/features/tax/presentation/tax_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSandboxTaxRepo implements TaxPeriodRepository {
  _FakeSandboxTaxRepo({required this.periods, this.failConfirmAttempts = 0});

  List<TaxPeriodResult> periods;
  int failConfirmAttempts;
  final List<String?> confirmKeys = [];
  final List<SandboxPitMethod?> draftPitMethods = [];
  final List<({TaxPriorDeclarationInput input, String? key})> priorCalls = [];
  int calculateCalls = 0;

  @override
  Future<List<TaxPeriodResult>> listTaxPeriods() async => periods;

  @override
  Future<TaxDemoCalculationResult> calculateDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? idempotencyKey,
  }) async {
    calculateCalls++;
    return TaxDemoCalculationResult(
      periodId: periodId,
      status: 'DRAFT_PREVIEW',
      official: false,
      sourceRevision: '12',
      calculation: TaxDraftCalculation(
        parameterVersion: '2026.3-draft',
        status: 'DRAFT_UNVERIFIED',
        official: false,
        bracketCode: 'B1',
        pitMethod: pitMethod.name,
        revenueYtdVnd: 1500000000,
        eligibleExpenseYtdVnd: 0,
        pitYtdVnd: 2500000,
        previouslyDeclaredVatVnd: 0,
        previouslyDeclaredPitVnd: 0,
        vatDueVnd: 51000000,
        pitDueVnd: 2500000,
      ),
    );
  }

  @override
  Future<TaxDemoCalculationResult> confirmDemoPeriod({
    required String periodId,
    required SandboxPitMethod pitMethod,
    String? sourceRevision,
    bool acceptExcludedExpenses = false,
    String? idempotencyKey,
  }) async {
    confirmKeys.add(idempotencyKey);
    if (failConfirmAttempts > 0) {
      failConfirmAttempts--;
      throw const TaxPeriodRepositoryException(
        'Không có kết nối mạng; chưa thể chốt kỳ thuế.',
        isNetworkError: true,
      );
    }
    periods = [
      for (final p in periods)
        if (p.id == periodId)
          TaxPeriodResult(
            id: p.id,
            label: p.label,
            startDate: p.startDate,
            endDate: p.endDate,
            status: 'DRAFT',
            confirmationStatus: 'DEMO_CONFIRMED',
            confirmedAt: '2026-12-29T00:30:00Z',
            revenueVnd: p.revenueVnd,
            ytdRevenueVnd: 1500000000,
            vatVnd: 51000000,
            pitVnd: 2500000,
            pitMethod: pitMethod.name,
          )
        else
          p,
    ];
    return TaxDemoCalculationResult.fromConfirmedPeriod(
      periods.firstWhere((p) => p.id == periodId),
    );
  }

  @override
  Future<TaxPriorDeclarationResult> importPriorDeclaration(
    TaxPriorDeclarationInput input, {
    String? idempotencyKey,
  }) async {
    priorCalls.add((input: input, key: idempotencyKey));
    const created = TaxPeriodResult(
      id: 'period-q1',
      label: '2026-Q1',
      startDate: '2026-01-01',
      endDate: '2026-03-31',
      status: 'DRAFT',
      confirmationStatus: 'DEMO_CONFIRMED',
      revenueVnd: 600000000,
      ytdRevenueVnd: 600000000,
      vatVnd: 6000000,
      pitVnd: 3000000,
    );
    periods = [created, ...periods];
    return const TaxPriorDeclarationResult(
      id: 'period-q1',
      periodLabel: '2026-Q1',
      startDate: '2026-01-01',
      endDate: '2026-03-31',
      createdAt: '2026-12-29T00:40:00Z',
    );
  }

  @override
  Future<bool> checkReturnDraftAvailable(
    String periodId, {
    SandboxPitMethod? pitMethod,
  }) async {
    draftPitMethods.add(pitMethod);
    return true;
  }

  @override
  Future<Uint8List?> downloadReturnDraftPdf(
    String periodId, {
    SandboxPitMethod? pitMethod,
  }) async {
    draftPitMethods.add(pitMethod);
    return Uint8List.fromList('%PDF-1.4\n%test\n'.codeUnits);
  }
}

class _FakeFileExporter implements DeviceFileExporter {
  final List<({Uint8List bytes, String fileName, String mimeType})> saved = [];

  @override
  Future<ExportedFileResult> saveAndOpen({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    bool openAfterSave = true,
  }) async {
    saved.add((bytes: bytes, fileName: fileName, mimeType: mimeType));
    return ExportedFileResult(
      fileName: fileName,
      location: 'Tải xuống/$fileName',
      opened: true,
    );
  }
}

void main() {
  const q3Confirmed = TaxPeriodResult(
    id: 'period-q3',
    label: '2026-Q3',
    startDate: '2026-07-01',
    endDate: '2026-09-30',
    status: 'DRAFT',
    confirmationStatus: 'DEMO_CONFIRMED',
    confirmedAt: '2026-10-01T08:00:00Z',
    revenueVnd: 900000000,
    ytdRevenueVnd: 900000000,
    vatVnd: 0,
    pitVnd: 0,
    pitMethod: 'NONE',
  );
  const q4Draft = TaxPeriodResult(
    id: 'period-q4',
    label: '2026-Q4',
    startDate: '2026-10-01',
    endDate: '2026-12-31',
    status: 'DRAFT',
    revenueVnd: 1500000000,
  );

  testWidgets(
    'chọn kỳ lịch sử đã chốt demo, kiểm tra PDF kèm pit_method và chốt kỳ demo giữ nguyên Idempotency-Key khi retry',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _FakeSandboxTaxRepo(
        periods: [q3Confirmed, q4Draft],
        failConfirmAttempts: 1,
      );
      final exporter = _FakeFileExporter();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            deviceFileExporterProvider.overrideWithValue(exporter),
            priorDeclarationHistoryScopeProvider.overrideWithValue(
              '${priorDeclarationHistoryKeyPrefix}test-scope-1',
            ),
          ],
          child: const MaterialApp(home: TaxReturnDraftScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Nhãn bắt buộc luôn hiển thị.
      expect(find.text(kTaxDemoDisclaimer), findsOneWidget);
      expect(find.text('2026-Q3 ✓'), findsOneWidget);
      expect(find.text('2026-Q4'), findsOneWidget);
      expect(find.text('51.000.000 ₫'), findsOneWidget);
      expect(find.text('2.500.000 ₫'), findsOneWidget);

      // Xem kỳ lịch sử đã chốt tạm không gọi thêm /calculate.
      final calcBeforeSwitch = repo.calculateCalls;
      await tester.tap(find.text('2026-Q3 ✓'));
      await tester.pumpAndSettle();
      expect(find.text('Đã chốt tạm'), findsOneWidget);
      expect(find.text('Chốt kỳ tạm tính'), findsNothing);
      expect(repo.calculateCalls, calcBeforeSwitch);

      // Quay lại kỳ 2026-Q4 kiểm tra tờ khai PDF và chốt kỳ tạm tính (retry sau lỗi mạng).
      await tester.tap(find.text('2026-Q4'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Xuất tờ khai PDF'));
      await tester.tap(find.text('Xuất tờ khai PDF'));
      await tester.pumpAndSettle();
      expect(repo.draftPitMethods.single, SandboxPitMethod.RATIO);
      expect(exporter.saved, hasLength(1));
      expect(exporter.saved.single.fileName, 'to_khai_2026-Q4.pdf');
      expect(exporter.saved.single.mimeType, 'application/pdf');
      expect(exporter.saved.single.bytes, isNotEmpty);
      expect(
        find.text('Đã lưu tờ khai PDF vào Tải xuống/to_khai_2026-Q4.pdf.'),
        findsOneWidget,
      );

      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Chốt kỳ tạm tính'));
      await tester.tap(find.text('Chốt kỳ tạm tính'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Chốt kỳ tạm tính'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Không có kết nối mạng; chưa thể chốt kỳ thuế.'),
        findsOneWidget,
      );

      ScaffoldMessenger.of(
        tester.element(find.byType(Scaffold)),
      ).hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Chốt kỳ tạm tính'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Chốt kỳ tạm tính'),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.confirmKeys, hasLength(2));
      expect(repo.confirmKeys[0], isNotNull);
      expect(repo.confirmKeys[1], repo.confirmKeys[0]);
      expect(find.text('Đã chốt tạm'), findsOneWidget);
    },
  );

  testWidgets(
    'nhập kỳ thuế lịch sử từ M-72 gửi đúng payload, chặn số thập phân và cập nhật danh sách kỳ',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _FakeSandboxTaxRepo(periods: [q3Confirmed, q4Draft]);

      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            priorDeclarationHistoryScopeProvider.overrideWithValue(
              '${priorDeclarationHistoryKeyPrefix}test-scope-2',
            ),
          ],
          child: const MaterialApp(home: TaxReturnDraftScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Nhập kỳ thuế lịch sử'));
      await tester.tap(find.text('Nhập kỳ thuế lịch sử'));
      await tester.pumpAndSettle();

      // Chặn doanh thu dạng thập phân 100.5 trước khi gọi repository.
      await tester.enterText(
        find.widgetWithText(TextField, 'Doanh thu đã kê khai (₫) *'),
        '100.5',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Mã / Số tờ khai đã nộp *'),
        'TK-2026-Q1',
      );
      await tester.ensureVisible(find.text('Lưu kỳ thuế lịch sử'));
      await tester.tap(find.text('Lưu kỳ thuế lịch sử'));
      await tester.pumpAndSettle();
      expect(repo.priorCalls, isEmpty);

      // Sửa lại doanh thu hợp lệ, thêm nhóm ngành thứ 2 và gửi.
      await tester.enterText(
        find.byKey(const ValueKey('sector-revenue-0')),
        '600000000',
      );
      await tester.ensureVisible(find.text('Thêm nhóm ngành'));
      await tester.tap(find.text('Thêm nhóm ngành'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('sector-revenue-1')),
        '900000000',
      );
      await tester.ensureVisible(find.text('Lưu kỳ thuế lịch sử'));
      await tester.tap(find.text('Lưu kỳ thuế lịch sử'));
      await tester.pumpAndSettle();

      expect(repo.priorCalls, hasLength(1));
      expect(repo.priorCalls.single.input.revenueBySector, {
        'GOODS_DISTRIBUTION': 600000000,
        'SERVICE': 900000000,
      });
      expect(repo.priorCalls.single.input.declarationReference, 'TK-2026-Q1');
      expect(repo.priorCalls.single.key, isNotNull);
      expect(find.text('2026-Q1 ✓'), findsOneWidget);
    },
  );

  testWidgets(
    'M-72 hiện "Chưa có dữ liệu" ở tổng thuế khi có GTGT 8tr nhưng thiếu TNCN, và giữ 0 ₫ khi API trả 0 thật',
    (tester) async {
      const partialQ4 = TaxPeriodResult(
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
      );
      final repo = _FakeSandboxTaxRepo(periods: [q3Confirmed, partialQ4]);

      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taxPeriodRepositoryProvider.overrideWithValue(repo),
            priorDeclarationHistoryScopeProvider.overrideWithValue(
              '${priorDeclarationHistoryKeyPrefix}test-scope-2',
            ),
          ],
          child: const MaterialApp(home: TaxReturnDraftScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 8.000.000 ₫ chỉ hiện ở dòng GTGT; tổng thuế phải là "Chưa có dữ liệu".
      expect(find.text('8.000.000 ₫'), findsOneWidget);
      expect(find.text('Chưa có dữ liệu'), findsOneWidget);

      // Chuyển sang kỳ 2026-Q3 có VAT=0 & PIT=0 thật -> giữ nguyên 0 ₫.
      await tester.tap(find.text('2026-Q3 ✓'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có dữ liệu'), findsNothing);
      expect(find.text('0 ₫'), findsNWidgets(3));
    },
  );
}
