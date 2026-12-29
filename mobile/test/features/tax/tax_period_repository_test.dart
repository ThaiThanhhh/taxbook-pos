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

  test('GET /tax/periods parses items', () async {
    final periods = await repository.listTaxPeriods();

    expect(adapter.lastRequest?.method, 'GET');
    expect(adapter.lastRequest?.uri.path, endsWith('/tax/periods'));
    expect(periods, hasLength(1));
    expect(periods.single.label, '2026-Q4');
    expect(periods.single.revenueVnd, 1000000000);
    expect(periods.single.method, PitMethodApi.RATIO_REVENUE);
    expect(periods.single.totalTaxVnd, 15000000);
  });

  test(
    'GET /tax/periods throws FormatException for invalid response',
    () async {
      adapter.respond = (request) => _jsonResponse({'periods': <Object?>[]});

      await expectLater(repository.listTaxPeriods(), throwsFormatException);
    },
  );

  test('POST calculate sends method and idempotency key', () async {
    final period = await repository.calculateTaxPeriod(
      periodId: 'period-q4',
      pitMethod: PitMethodApi.PROFIT_15,
      idempotencyKey: '  request-key  ',
    );

    final request = adapter.lastRequest!;
    expect(request.method, 'POST');
    expect(request.uri.path, endsWith('/tax/periods/period-q4/calculate'));
    expect(_decodePayload(request.data), {'pit_method': 'PROFIT_15'});
    expect(request.headers['Idempotency-Key'], 'request-key');
    expect(period.status, 'DRAFT');
    expect(period.pitVnd, 5000000);
  });

  test('POST confirm returns the confirmed tax period', () async {
    adapter.respond = (request) =>
        _jsonResponse(_periodJson(status: 'CONFIRMED'));

    final period = await repository.confirmPeriod(
      'period-q4',
      idempotencyKey: 'confirm-period-key',
    );

    expect(adapter.lastRequest?.method, 'POST');
    expect(
      adapter.lastRequest?.uri.path,
      endsWith('/tax/periods/period-q4/confirm'),
    );
    expect(
      adapter.lastRequest?.headers['Idempotency-Key'],
      'confirm-period-key',
    );
    expect(period.status, 'CONFIRMED');
  });

  test('POST confirm translates PERIOD_LOCKED to Vietnamese', () async {
    adapter.respond = (request) => _jsonResponse({
      'error': {'code': 'PERIOD_LOCKED'},
    }, status: HttpStatus.conflict);

    await expectLater(
      repository.confirmPeriod('period-q4'),
      throwsA(
        isA<TaxPeriodRepositoryException>().having(
          (error) => error.message,
          'message',
          'Kỳ thuế này đã chốt, không thể chỉnh sửa hoặc chốt lại (PERIOD_LOCKED).',
        ),
      ),
    );
  });

  test(
    'return draft check accepts binary PDF and reports network errors',
    () async {
      adapter.respond = (request) => ResponseBody.fromBytes(
        Uint8List.fromList([1, 2, 3]),
        HttpStatus.ok,
        headers: {
          Headers.contentTypeHeader: ['application/pdf'],
        },
      );

      expect(await repository.checkReturnDraftAvailable('period-q4'), isTrue);
      expect(adapter.lastRequest?.method, 'GET');
      expect(
        adapter.lastRequest?.uri.path,
        endsWith('/tax/periods/period-q4/return-draft'),
      );

      adapter.respond = (request) {
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      };
      await expectLater(
        repository.checkReturnDraftAvailable('period-q4'),
        throwsA(isA<TaxPeriodRepositoryException>()),
      );
    },
  );

  test('remoteTaxPeriodsProvider preserves connection errors', () async {
    final failingAdapter = _FakeHttpClientAdapter((request) {
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
      );
    });
    final failingDio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
      ..httpClientAdapter = failingAdapter;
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
    final subscription = container.listen(
      remoteTaxPeriodsProvider,
      (_, next) {
        if (next.hasError && !error.isCompleted) {
          error.complete(next.error!);
        }
      },
      fireImmediately: true,
    );
    addTearDown(subscription.close);

    final caught = await error.future.timeout(const Duration(seconds: 5));
    expect(caught, isA<DioException>());
  });

  test('period lookup matches dates without posting blocked calculation', () async {
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(apiClient)],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      remoteTaxPeriodProvider((
        from: DateTime(2026, 10, 1),
        to: DateTime(2026, 12, 31),
      )).future,
    );

    expect(result?.label, '2026-Q4');
    expect(
      adapter.lastRequest?.uri.path,
      endsWith('/tax/periods'),
    );
  });

  test('reads a confirmed period without posting a calculation', () async {
    adapter.respond = (request) {
      if (request.uri.path.endsWith('/tax/periods')) {
        return _jsonResponse({
          'items': [_periodJson(status: 'CONFIRMED')],
        });
      }
    fail('A period lookup must not post an official calculation');
    };
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(apiClient)],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      remoteTaxPeriodProvider((
        from: DateTime(2026, 10, 1),
        to: DateTime(2026, 12, 31),
      )).future,
    );

    expect(result?.isLocked, isTrue);
    expect(adapter.lastRequest?.method, 'GET');
  });

  test('reads existing draft values without recalculating tax', () async {
    adapter.respond = (request) => _jsonResponse({
      'items': [_periodJson()],
    });
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(apiClient)],
    );
    addTearDown(container.dispose);

    final result = await container.read(
      remoteTaxPeriodProvider((
        from: DateTime(2026, 10, 1),
        to: DateTime(2026, 12, 31),
      )).future,
    );

    expect(result?.id, 'period-q4');
    expect(result?.totalTaxVnd, 15000000);
    expect(adapter.lastRequest?.method, 'GET');
  });
}

Map<String, dynamic> _periodJson({String status = 'DRAFT'}) => {
  'id': 'period-q4',
  'label': '2026-Q4',
  'start_date': '2026-10-01',
  'end_date': '2026-12-31',
  'revenue_vnd': 1000000000,
  'vat_vnd': 10000000,
  'pit_vnd': 5000000,
  'method': 'RATIO_REVENUE',
  'param_set_id': 'params-2026',
  'status': status,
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
