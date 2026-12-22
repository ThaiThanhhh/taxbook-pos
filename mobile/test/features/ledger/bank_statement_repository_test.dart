import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/ledger/data/bank_statement_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('imports CSV multipart and parses API result', () async {
    final (repository, dio, adapter) = _build((_) {
      return _json({
        'imported': 3,
        'auto_matched': 2,
        'unmatched': 1,
      }, status: HttpStatus.created);
    });
    addTearDown(() => dio.close(force: true));

    final result = await repository.importCsv(
      Uint8List.fromList([1, 2]),
      'statement.csv',
    );

    expect(adapter.lastRequest?.method, 'POST');
    expect(adapter.lastRequest?.uri.path, endsWith('/bank-statements/import'));
    expect(adapter.lastRequest?.data, isA<FormData>());
    expect(result.importedCount, 3);
    expect(result.errorCount, 1);
    expect(result.isOfflineFallback, isFalse);
  });

  test('lists bank matches and submits match action', () async {
    final (repository, dio, adapter) = _build((request) {
      if (request.method == 'GET') {
        return _json({
          'items': [_bankLineJson()],
          'next_cursor': null,
        });
      }
      return _json(_bankLineJson(status: 'MATCHED'));
    });
    addTearDown(() => dio.close(force: true));

    final result = await repository.listMatches(status: 'UNMATCHED');
    expect(result.items, hasLength(1));
    expect(result.items.single.suggestedEntryTitle, 'Bút toán gợi ý');
    expect(result.isOfflineFallback, isFalse);
    expect(adapter.lastRequest?.queryParameters, {'status': 'UNMATCHED'});

    final updated = await repository.matchLine(
      'bank-1',
      matched: true,
      idempotencyKey: 'match-key-1',
    );
    expect(adapter.lastRequest?.method, 'POST');
    expect(
      adapter.lastRequest?.uri.path,
      endsWith('/bank-statements/bank-1/match'),
    );
    expect(adapter.lastRequest?.headers['Idempotency-Key'], 'match-key-1');
    expect(_decodePayload(adapter.lastRequest?.data), {
      'action': 'CONFIRM',
      'ledger_id': 'ledger-1',
    });
    expect(updated.status, 'MATCHED');
  });

  test(
    'fails loudly instead of faking local commit when live match loses network',
    () async {
      final (repository, dio, adapter) = _build((request) {
        if (request.method == 'GET') {
          return _json({
            'items': [_bankLineJson()],
            'next_cursor': null,
          });
        }
        throw DioException(
          requestOptions: request,
          type: DioExceptionType.connectionError,
        );
      });
      addTearDown(() => dio.close(force: true));

      await repository.listMatches(status: 'UNMATCHED');

      await expectLater(
        repository.matchLine(
          'bank-1',
          matched: true,
          idempotencyKey: 'live-retry-key',
        ),
        throwsA(isA<BankStatementRepositoryException>()),
      );
      expect(adapter.lastRequest?.headers['Idempotency-Key'], 'live-retry-key');
    },
  );

  test('uses clearly marked sample matches offline', () async {
    final (repository, dio, _) = _build((request) {
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
      );
    });
    addTearDown(() => dio.close(force: true));

    final result = await repository.listMatches();
    expect(result.isOfflineFallback, isTrue);
    expect(result.items, hasLength(2));

    final updated = await repository.matchLine('offline-bank-2', matched: true);
    expect(updated.status, 'MATCHED');
  });

  test('updates offline demo matches without making another request', () async {
    final (repository, dio, adapter) = _build((request) {
      throw DioException(
        requestOptions: request,
        type: DioExceptionType.connectionError,
      );
    });
    addTearDown(() => dio.close(force: true));

    await repository.listMatches();
    final lastRequest = adapter.lastRequest;

    final updated = repository.matchOfflineLine(
      'offline-bank-2',
      matched: true,
    );

    expect(updated.status, 'MATCHED');
    expect(adapter.lastRequest, same(lastRequest));
  });
}

Map<String, dynamic> _bankLineJson({String status = 'UNMATCHED'}) => {
  'id': 'bank-1',
  'txn_date': '2026-12-01',
  'amount_vnd': 1250000,
  'description': 'Thanh toán đơn hàng',
  'status': status,
  'suggested_ledger_id': 'ledger-1',
};

Object _decodePayload(Object? data) {
  if (data is String) return jsonDecode(data) as Object;
  return data ?? fail('Expected request body.');
}

ResponseBody _json(Object body, {int status = HttpStatus.ok}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

(BankStatementRepository, Dio, _FakeAdapter) _build(
  ResponseBody Function(RequestOptions request) handler,
) {
  final adapter = _FakeAdapter(handler);
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
    ..httpClientAdapter = adapter;
  final client = ApiClient(
    env: const AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: 'https://example.test/api/v1',
      enableHttpLog: false,
    ),
    tokenStorage: InMemoryTokenStorage(),
    dio: dio,
  );
  return (BankStatementRepository(client), dio, adapter);
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final ResponseBody Function(RequestOptions request) _handler;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}
