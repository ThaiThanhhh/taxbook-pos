import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/tax/data/tax_period_repository.dart';
import 'package:dt13_pos/features/tax/domain/tax_period_model.dart';
import 'package:dt13_pos/features/tax/presentation/providers/tax_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _FakeHttpClientAdapter adapter;
  late Dio dio;
  late ApiClient apiClient;
  late RemoteTaxPeriodRepository repository;

  setUp(() {
    adapter = _FakeHttpClientAdapter((request) {
      if (request.uri.path.endsWith('/tax/periods')) {
        return _jsonResponse({
          'items': [_periodJson()],
        });
      }
      if (request.uri.path.endsWith('/calculate')) {
        return _jsonResponse(_demoCalculationJson());
      }
      if (request.uri.path.endsWith('/confirm')) {
        return _jsonResponse(_demoConfirmJson());
      }
      if (request.uri.path.endsWith('/prior-declarations')) {
        return _jsonResponse({
          'id': 'prior-2026-q1',
          'period_label': '2026-Q1',
          'start_date': '2026-01-01',
          'end_date': '2026-03-31',
          'created_at': '2026-12-29T00:40:00Z',
          'official': false,
        }, status: HttpStatus.created);
      }
      return _jsonResponse(_periodJson());
    });
    dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
      ..httpClientAdapter = adapter;
    apiClient = ApiClient(
      env: const AppEnv(
        flavor: Flavor.dev,
        apiBaseUrl: 'https://example.test/api/v1',
        enableHttpLog: false,
      ),
      tokenStorage: InMemoryTokenStorage(),
      dio: dio,
    );
    repository = RemoteTaxPeriodRepository(apiClient);
  });

  tearDown(() {
    dio.close(force: true);
  });

  test('GET /tax/periods đọc đầy đủ kỳ nháp và kỳ đã chốt demo', () async {
    adapter.respond = (request) => _jsonResponse({
      'items': [
        _periodJson(
          id: 'period-q3',
          label: '2026-Q3',
          startDate: '2026-07-01',
          endDate: '2026-09-30',
          confirmationStatus: 'DEMO_CONFIRMED',
          pitMethod: 'RATIO',
          vatVnd: 51000000,
          pitVnd: 2500000,
        ),
        _periodJson(),
      ],
    });

    final periods = await repository.listTaxPeriods();

    expect(adapter.lastRequest?.method, 'GET');
    expect(adapter.lastRequest?.uri.path, endsWith('/tax/periods'));
    expect(periods, hasLength(2));
    expect(periods[0].isDemoConfirmed, isTrue);
    expect(periods[0].isClosedForDemo, isTrue);
    expect(periods[0].pitMethod, 'RATIO');
    expect(periods[0].totalTaxVnd, 53500000);
    expect(periods[1].label, '2026-Q4');
    expect(periods[1].isClosedForDemo, isFalse);
  });

  test(
    'GET /tax/periods ném FormatException khi phản hồi sai cấu trúc',
    () async {
      adapter.respond = (request) => _jsonResponse({'periods': <Object?>[]});
      await expectLater(repository.listTaxPeriods(), throwsFormatException);
    },
  );

  test(
    'POST /tax/demo/periods/{id}/calculate gửi pit_method RATIO, Idempotency-Key và đọc vat_due_vnd/pit_due_vnd',
    () async {
      final result = await repository.calculateDemoPeriod(
        periodId: 'period-q4',
        pitMethod: SandboxPitMethod.RATIO,
        idempotencyKey: '  calc-key-1  ',
      );

      final request = adapter.lastRequest!;
      expect(request.method, 'POST');
      expect(
        request.uri.path,
        endsWith('/tax/demo/periods/period-q4/calculate'),
      );
      expect(_decodePayload(request.data), {'pit_method': 'RATIO'});
      expect(request.headers['Idempotency-Key'], 'calc-key-1');
      expect(result.official, isFalse);
      expect(result.calculation.vatDueVnd, 51000000);
      expect(result.calculation.pitDueVnd, 2500000);
      expect(result.calculation.totalDueVnd, 53500000);
      expect(result.calculation.revenueYtdVnd, 1500000000);
      expect(result.expenseReview?.needsInformationCount, 1);
      expect(result.calculation.activityLines, hasLength(2));
    },
  );

  test(
    'POST /tax/demo/periods/{id}/calculate dịch lỗi 409 TAX_INPUT_UNAVAILABLE kèm tên quý thiếu',
    () async {
      adapter.respond = (request) => _jsonResponse({
        'error': {
          'code': 'TAX_INPUT_UNAVAILABLE',
          'message': 'Prior quarter must be confirmed first',
          'details': [
            {'period_label': '2026-Q3'},
          ],
        },
      }, status: HttpStatus.conflict);

      await expectLater(
        repository.calculateDemoPeriod(
          periodId: 'period-q4',
          pitMethod: SandboxPitMethod.RATIO,
        ),
        throwsA(
          isA<TaxPeriodRepositoryException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having(
                (e) => e.isTaxInputUnavailable,
                'isTaxInputUnavailable',
                true,
              )
              .having((e) => e.missingPeriodLabels, 'missingPeriodLabels', [
                '2026-Q3',
              ])
              .having((e) => e.message, 'message', contains('2026-Q3')),
        ),
      );
    },
  );

  test(
    'POST /tax/demo/periods/{id}/confirm gửi Idempotency-Key, pit_method và nhận DEMO_CONFIRMED',
    () async {
      final result = await repository.confirmDemoPeriod(
        periodId: 'period-q4',
        pitMethod: SandboxPitMethod.INCOME,
        sourceRevision: '42',
        acceptExcludedExpenses: true,
        idempotencyKey: 'confirm-demo-key',
      );

      final request = adapter.lastRequest!;
      expect(request.method, 'POST');
      expect(request.uri.path, endsWith('/tax/demo/periods/period-q4/confirm'));
      expect(request.headers['Idempotency-Key'], 'confirm-demo-key');
      expect(_decodePayload(request.data), {
        'pit_method': 'INCOME',
        'source_revision': '42',
        'accept_excluded_expenses': true,
      });
      expect(result.isDemoConfirmed, isTrue);
      expect(result.official, isFalse);
    },
  );

  test(
    'POST /tax/demo/periods/{id}/confirm dịch lỗi 409 TAX_EXPENSE_REVIEW_REQUIRED',
    () async {
      adapter.respond = (request) => _jsonResponse({
        'error': {
          'code': 'TAX_EXPENSE_REVIEW_REQUIRED',
          'message': 'Resolve expenses needing evidence',
        },
      }, status: HttpStatus.conflict);

      await expectLater(
        repository.confirmDemoPeriod(
          periodId: 'period-q4',
          pitMethod: SandboxPitMethod.INCOME,
        ),
        throwsA(
          isA<TaxPeriodRepositoryException>().having(
            (e) => e.isExpenseReviewRequired,
            'isExpenseReviewRequired',
            true,
          ),
        ),
      );
    },
  );

  test(
    'checkReturnDraftAvailable gửi pit_method query và kiểm tra PDF trả về',
    () async {
      adapter.respond = (request) => ResponseBody.fromBytes(
        Uint8List.fromList([0x25, 0x50, 0x44, 0x46]),
        HttpStatus.ok,
        headers: {
          Headers.contentTypeHeader: ['application/pdf'],
        },
      );

      expect(
        await repository.checkReturnDraftAvailable(
          'period-q4',
          pitMethod: SandboxPitMethod.RATIO,
        ),
        isTrue,
      );
      expect(adapter.lastRequest?.method, 'GET');
      expect(
        adapter.lastRequest?.uri.path,
        endsWith('/tax/periods/period-q4/return-draft'),
      );
      expect(adapter.lastRequest?.queryParameters['pit_method'], 'RATIO');
    },
  );

  test(
    'demoTaxCalculationProvider gọi /tax/demo/periods/{id}/calculate cho kỳ DRAFT',
    () async {
      final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        demoTaxCalculationProvider((
          from: DateTime(2026, 10, 1),
          to: DateTime(2026, 12, 31),
          pitMethod: SandboxPitMethod.RATIO,
        )).future,
      );

      expect(result, isNotNull);
      expect(result!.calculation.vatDueVnd, 51000000);
      expect(result.calculation.pitDueVnd, 2500000);
      expect(
        adapter.lastRequest?.uri.path,
        endsWith('/tax/demo/periods/period-q4/calculate'),
      );
    },
  );

  test(
    'demoTaxCalculationProvider không gọi /calculate lại với kỳ đã DEMO_CONFIRMED',
    () async {
      adapter.respond = (request) {
        if (request.uri.path.endsWith('/tax/periods')) {
          return _jsonResponse({
            'items': [
              _periodJson(
                confirmationStatus: 'DEMO_CONFIRMED',
                pitMethod: 'RATIO',
                vatVnd: 51000000,
                pitVnd: 2500000,
              ),
            ],
          });
        }
        fail('Không được gọi /calculate lại cho kỳ đã DEMO_CONFIRMED');
      };

      final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        demoTaxCalculationProvider((
          from: DateTime(2026, 10, 1),
          to: DateTime(2026, 12, 31),
          pitMethod: SandboxPitMethod.RATIO,
        )).future,
      );

      expect(result, isNotNull);
      expect(result!.isDemoConfirmed, isTrue);
      expect(result.calculation.vatDueVnd, 51000000);
      expect(result.calculation.pitDueVnd, 2500000);
      expect(adapter.lastRequest?.method, 'GET');
    },
  );

  test(
    'remoteTaxPeriodsProvider giữ nguyên lỗi mạng thay vì nuốt lỗi',
    () async {
      final failingAdapter = _FakeHttpClientAdapter((request) {
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      });
      final failingDio = Dio(
        BaseOptions(baseUrl: 'https://example.test/api/v1'),
      )..httpClientAdapter = failingAdapter;
      final failingClient = ApiClient(
        env: const AppEnv(
          flavor: Flavor.dev,
          apiBaseUrl: 'https://example.test/api/v1',
          enableHttpLog: false,
        ),
        tokenStorage: InMemoryTokenStorage(),
        dio: failingDio,
      );
      addTearDown(() => failingDio.close(force: true));

      final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(failingClient)],
      );
      addTearDown(container.dispose);

      final error = Completer<Object>();
      final subscription = container.listen(remoteTaxPeriodsProvider, (
        _,
        next,
      ) {
        if (next.hasError && !error.isCompleted) {
          error.complete(next.error!);
        }
      }, fireImmediately: true);
      addTearDown(subscription.close);

      final caught = await error.future.timeout(const Duration(seconds: 5));
      expect(caught, isA<DioException>());
    },
  );

  test(
    'POST /tax/demo/prior-declarations gửi đủ payload, Idempotency-Key và đọc kết quả 201',
    () async {
      final result = await repository.importPriorDeclaration(
        const TaxPriorDeclarationInput(
          taxYear: 2026,
          filingPeriod: TaxPriorFilingPeriod.QUARTER,
          periodNumber: 1,
          revenueBySector: {'GOODS_DISTRIBUTION': 600000000},
          eligibleExpenseVnd: 200000000,
          vatDeclaredVnd: 6000000,
          pitDeclaredVnd: 3000000,
          declarationReference: 'TK-2026-Q1-001',
        ),
        idempotencyKey: 'prior-key-1',
      );

      final request = adapter.lastRequest!;
      expect(request.method, 'POST');
      expect(request.uri.path, endsWith('/tax/demo/prior-declarations'));
      expect(request.headers['Idempotency-Key'], 'prior-key-1');
      expect(_decodePayload(request.data), {
        'tax_year': 2026,
        'filing_period': 'QUARTER',
        'period_number': 1,
        'revenue_by_sector': {'GOODS_DISTRIBUTION': 600000000},
        'eligible_expense_vnd': 200000000,
        'vat_declared_vnd': 6000000,
        'pit_declared_vnd': 3000000,
        'declaration_reference': 'TK-2026-Q1-001',
      });
      expect(result.id, 'prior-2026-q1');
      expect(result.periodLabel, '2026-Q1');
      expect(result.official, isFalse);
    },
  );

  test(
    'POST /tax/demo/prior-declarations dịch 409 TAX_PERIOD_OVERLAP và chặn thiếu mã/ảnh tờ khai',
    () async {
      await expectLater(
        repository.importPriorDeclaration(
          const TaxPriorDeclarationInput(
            taxYear: 2026,
            filingPeriod: TaxPriorFilingPeriod.QUARTER,
            periodNumber: 1,
            revenueBySector: {'SERVICE': 100000000},
            eligibleExpenseVnd: 0,
            vatDeclaredVnd: 0,
            pitDeclaredVnd: 0,
          ),
        ),
        throwsA(
          isA<TaxPeriodRepositoryException>().having(
            (e) => e.statusCode,
            'statusCode',
            422,
          ),
        ),
      );

      adapter.respond = (request) => _jsonResponse({
        'error': {
          'code': 'TAX_PERIOD_OVERLAP',
          'message': 'Overlaps with existing period',
        },
      }, status: HttpStatus.conflict);

      await expectLater(
        repository.importPriorDeclaration(
          const TaxPriorDeclarationInput(
            taxYear: 2026,
            filingPeriod: TaxPriorFilingPeriod.QUARTER,
            periodNumber: 1,
            revenueBySector: {'SERVICE': 100000000},
            eligibleExpenseVnd: 0,
            vatDeclaredVnd: 0,
            pitDeclaredVnd: 0,
            declarationReference: 'TK-01',
          ),
        ),
        throwsA(
          isA<TaxPeriodRepositoryException>().having(
            (e) => e.isPeriodOverlap,
            'isPeriodOverlap',
            true,
          ),
        ),
      );
    },
  );

  test(
    'POST /tax/demo/periods/{id}/confirm dịch lỗi 409 PARAMETER_MISMATCH',
    () async {
      adapter.respond = (request) => _jsonResponse({
        'error': {
          'code': 'PARAMETER_MISMATCH',
          'message': 'Below-threshold revenue notice is an annual filing',
        },
      }, status: HttpStatus.conflict);

      await expectLater(
        repository.confirmDemoPeriod(
          periodId: 'period-q4',
          pitMethod: SandboxPitMethod.RATIO,
        ),
        throwsA(
          isA<TaxPeriodRepositoryException>()
              .having((e) => e.isParameterMismatch, 'isParameterMismatch', true)
              .having((e) => e.message, 'message', contains('theo năm')),
        ),
      );
    },
  );

  test(
    'fromConfirmedPeriod giữ đúng thuế kỳ TV-17 (8tr), không gán làm VAT lũy kế và không điền 0 cho trường thiếu',
    () {
      const confirmedPeriod = TaxPeriodResult(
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
        activityLines: [
          TaxSectorCalculation(
            industryGroup: 'GOODS_DISTRIBUTION',
            periodRevenueVnd: 800000000,
            revenueYtdVnd: 1600000000,
            vatPeriodVnd: 8000000,
            vatYtdVnd: 16000000,
          ),
        ],
      );

      final result = TaxDemoCalculationResult.fromConfirmedPeriod(
        confirmedPeriod,
      );
      final calc = result.calculation;

      expect(calc.vatDueVnd, 8000000);
      expect(calc.vatPeriodVnd, 8000000);
      expect(calc.vatYtdVnd, isNull);
      expect(calc.pitDueVnd, 2000000);
      expect(calc.pitYtdVnd, isNull);
      expect(calc.revenueYtdVnd, 1600000000);
      expect(calc.eligibleExpenseYtdVnd, isNull);
      expect(calc.previouslyDeclaredVatVnd, isNull);
      expect(calc.previouslyDeclaredPitVnd, isNull);
      expect(calc.totalDueVnd, 10000000);
      expect(calc.activityLines.single.vatYtdVnd, 16000000);
    },
  );

  test(
    'fromConfirmedPeriod giữ null khi payload thiếu doanh thu lũy kế và số thuế',
    () {
      const sparseConfirmed = TaxPeriodResult(
        id: 'period-sparse',
        label: '2026-Q4',
        startDate: '2026-10-01',
        endDate: '2026-12-31',
        status: 'DRAFT',
        confirmationStatus: 'DEMO_CONFIRMED',
        revenueVnd: 800000000,
      );

      final calc = TaxDemoCalculationResult.fromConfirmedPeriod(
        sparseConfirmed,
      ).calculation;

      expect(calc.revenueYtdVnd, isNull);
      expect(calc.bracketCode, isNull);
      expect(calc.vatDueVnd, isNull);
      expect(calc.pitDueVnd, isNull);
      expect(calc.totalDueVnd, isNull);
      expect(calc.eligibleExpenseYtdVnd, isNull);
      expect(calc.previouslyDeclaredVatVnd, isNull);
      expect(calc.previouslyDeclaredPitVnd, isNull);
    },
  );

  test(
    'totalDueVnd và totalTaxVndOrNull trả null khi thiếu một sắc thuế, giữ 0 khi API trả 0 thật',
    () {
      const missingPit = TaxPeriodResult(
        id: 'period-missing-pit',
        label: '2026-Q4',
        startDate: '2026-10-01',
        endDate: '2026-12-31',
        status: 'DRAFT',
        confirmationStatus: 'DEMO_CONFIRMED',
        vatVnd: 8000000,
      );
      expect(missingPit.totalTaxVndOrNull, isNull);
      expect(
        TaxDemoCalculationResult.fromConfirmedPeriod(
          missingPit,
        ).calculation.totalDueVnd,
        isNull,
      );

      const missingVat = TaxPeriodResult(
        id: 'period-missing-vat',
        label: '2026-Q4',
        startDate: '2026-10-01',
        endDate: '2026-12-31',
        status: 'DRAFT',
        confirmationStatus: 'DEMO_CONFIRMED',
        pitVnd: 2000000,
      );
      expect(missingVat.totalTaxVndOrNull, isNull);
      expect(
        TaxDemoCalculationResult.fromConfirmedPeriod(
          missingVat,
        ).calculation.totalDueVnd,
        isNull,
      );

      const realZero = TaxPeriodResult(
        id: 'period-zero',
        label: '2026-Q4',
        startDate: '2026-10-01',
        endDate: '2026-12-31',
        status: 'DRAFT',
        confirmationStatus: 'DEMO_CONFIRMED',
        vatVnd: 0,
        pitVnd: 0,
      );
      expect(realZero.totalTaxVndOrNull, 0);
      expect(
        TaxDemoCalculationResult.fromConfirmedPeriod(
          realZero,
        ).calculation.totalDueVnd,
        0,
      );
    },
  );
}

Map<String, dynamic> _periodJson({
  String id = 'period-q4',
  String label = '2026-Q4',
  String startDate = '2026-10-01',
  String endDate = '2026-12-31',
  String status = 'DRAFT',
  String? confirmationStatus,
  String? pitMethod,
  int revenueVnd = 1500000000,
  int vatVnd = 0,
  int pitVnd = 0,
}) => {
  'id': id,
  'label': label,
  'start_date': startDate,
  'end_date': endDate,
  'revenue_vnd': revenueVnd,
  'ytd_revenue_vnd': revenueVnd,
  'vat_vnd': vatVnd,
  'pit_vnd': pitVnd,
  'status': status,
  'confirmation_status': ?confirmationStatus,
  'pit_method': ?pitMethod,
  'param_set_id': 'params-2026',
  'parameter_version': '2026.3-draft',
  'official': false,
};

Map<String, dynamic> _demoCalculationJson() => {
  'period_id': 'period-q4',
  'source_revision': '17',
  'parameter_id': 'params-2026',
  'status': 'DRAFT_PREVIEW',
  'official': false,
  'stale': false,
  'expense_review': {
    'excluded_expenses': [
      {
        'id': 'exp-1',
        'reason': 'MISSING_DOCUMENT',
        'needs_information': true,
        'amount_vnd': 500000,
      },
    ],
    'excluded_expense_total_vnd': 500000,
    'needs_information_count': 1,
    'warnings': <String>[],
  },
  'calculation': {
    'parameter_version': '2026.3-draft',
    'status': 'DRAFT_UNVERIFIED',
    'official': false,
    'bracket_code': 'B1',
    'pit_method': 'RATIO',
    'revenue_ytd_vnd': 1500000000,
    'eligible_expense_ytd_vnd': 0,
    'vat_period_vnd': 51000000,
    'vat_ytd_vnd': 51000000,
    'pit_ytd_vnd': 2500000,
    'previously_declared_vat_vnd': 0,
    'previously_declared_pit_vnd': 0,
    'vat_due_vnd': 51000000,
    'pit_due_vnd': 2500000,
    'activity_lines': [
      {
        'industry_group': 'SERVICE',
        'period_revenue_vnd': 900000000,
        'revenue_ytd_vnd': 900000000,
        'eligible_expense_ytd_vnd': 0,
        'allocated_threshold_vnd': 900000000,
        'vat_period_vnd': 45000000,
        'vat_ytd_vnd': 45000000,
        'pit_base_ytd_vnd': 0,
        'pit_ytd_vnd': 0,
      },
      {
        'industry_group': 'GOODS_DISTRIBUTION',
        'period_revenue_vnd': 600000000,
        'revenue_ytd_vnd': 600000000,
        'eligible_expense_ytd_vnd': 0,
        'allocated_threshold_vnd': 100000000,
        'vat_period_vnd': 6000000,
        'vat_ytd_vnd': 6000000,
        'pit_base_ytd_vnd': 500000000,
        'pit_ytd_vnd': 2500000,
      },
    ],
  },
};

Map<String, dynamic> _demoConfirmJson() => {
  'id': 'confirm-1',
  'household_id': 'hh-1',
  'period_id': 'period-q4',
  'snapshot_id': 'snap-1',
  'parameter_id': 'params-2026',
  'parameter_version': '2026.3-draft',
  'source_revision': '42',
  'status': 'DEMO_CONFIRMED',
  'confirmed': true,
  'official': false,
  'confirmed_at': '2026-12-29T00:00:00Z',
  'calculation': _demoCalculationJson()['calculation'],
};

Object _decodePayload(Object? data) {
  if (data is String) return jsonDecode(data) as Object;
  return data ?? fail('Expected JSON request payload, got null');
}

ResponseBody _jsonResponse(Object body, {int status = HttpStatus.ok}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.respond);

  ResponseBody Function(RequestOptions request) respond;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}
