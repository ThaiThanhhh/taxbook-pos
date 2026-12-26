import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/ledger/data/bank_match_outbox.dart';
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
    expect(_decodePayload(adapter.lastRequest?.data), {
      'action': 'CONFIRM',
      'ledger_id': 'ledger-1',
    });
    expect(adapter.lastRequest?.headers['Idempotency-Key'], 'match-key-1');
    expect(updated.status, 'MATCHED');
  });

  test('a real match failure is not reported as a local committed match', () async {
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

    await expectLater(
      repository.matchLine(
        'offline-bank-2',
        matched: true,
        idempotencyKey: 'match-key-2',
      ),
      throwsA(isA<BankStatementRepositoryException>()),
    );
  });

  test('maps a locked-period API conflict to a repository exception', () async {
    final (repository, dio, _) = _build((request) {
      if (request.method == 'GET') {
        return _json({'items': [_bankLineJson()], 'next_cursor': null});
      }
      return _json({'message': 'locked'}, status: HttpStatus.conflict);
    });
    addTearDown(() => dio.close(force: true));

    await repository.listMatches();
    await expectLater(
      repository.matchLine(
        'bank-1',
        matched: true,
        idempotencyKey: 'locked-match-key',
      ),
      throwsA(isA<BankStatementRepositoryException>()),
    );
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

  test('persists an offline bank action and replays it after database reopen', () async {
    final dir = await Directory.systemTemp.createTemp('bank-outbox-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}local.sqlite');
    final firstDb = AppDatabase(NativeDatabase(file));
    final (firstRepository, firstDio, firstAdapter) = _build((request) {
      if (request.method == 'GET') return _json({'items': [_bankLineJson()], 'next_cursor': null});
      throw DioException(requestOptions: request, type: DioExceptionType.connectionError);
    }, outbox: BankMatchOutbox(firstDb));
    addTearDown(() => firstDio.close(force: true));

    await firstRepository.listMatches();
    final pending = await firstRepository.matchLine(
      'bank-1',
      matched: true,
      idempotencyKey: 'durable-key-1',
    );
    expect(pending.syncPending, isTrue);
    expect(pending.status, 'UNMATCHED');
    expect(await BankMatchOutbox(firstDb).pendingCount(), 1);
    expect(firstAdapter.requests.last.headers['Idempotency-Key'], 'durable-key-1');

    await firstDb.close();
    final reopenedDb = AppDatabase(NativeDatabase(file));
    addTearDown(reopenedDb.close);
    var replayAttempts = 0;
    final (reopenedRepository, reopenedDio, reopenedAdapter) = _build((request) {
      if (request.method == 'POST') {
        replayAttempts++;
        if (replayAttempts == 1) {
          throw DioException(
            requestOptions: request,
            type: DioExceptionType.connectionError,
          );
        }
        return _json(_bankLineJson(status: 'MATCHED'));
      }
      return _json({'items': [_bankLineJson()], 'next_cursor': null});
    }, outbox: BankMatchOutbox(reopenedDb));
    addTearDown(() => reopenedDio.close(force: true));

    final result = await reopenedRepository.listMatches();
    expect(result.items.single.status, 'UNMATCHED');
    expect(reopenedAdapter.requests.first.method, 'POST');
    expect(reopenedAdapter.requests.first.headers['Idempotency-Key'], 'durable-key-1');
    expect(await BankMatchOutbox(reopenedDb).pendingCount(), 1);

    await reopenedRepository.flushPendingActions();
    final postRequests = reopenedAdapter.requests
        .where((request) => request.method == 'POST')
        .toList();
    expect(postRequests, hasLength(2));
    expect(postRequests.last.headers['Idempotency-Key'], 'durable-key-1');
    expect(await BankMatchOutbox(reopenedDb).pendingCount(), 0);
  });

  test('retains a server conflict for review instead of retrying forever', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final queue = BankMatchOutbox(db);
    await queue.enqueue(
      idempotencyKey: 'conflict-key',
      lineId: 'bank-1',
      payloadJson: '{"action":"CONFIRM","ledger_id":"ledger-1"}',
      createdAt: '2026-12-21T00:00:00.000Z',
    );
    final (repository, dio, _) = _build((request) => _json({'error': 'conflict'}, status: HttpStatus.conflict), outbox: queue);
    addTearDown(() => dio.close(force: true));

    await repository.flushPendingActions();
    expect(await queue.pendingCount(), 0);
    final row = await db.customSelect(
      'SELECT state, last_error_code FROM ledger_bank_match_outbox WHERE idempotency_key = ?',
      variables: const [Variable<String>('conflict-key')],
    ).getSingle();
    expect(row.read<String>('state'), 'CONFLICT');
    expect(row.read<String>('last_error_code'), 'http_409');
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
  {
    BankMatchOutbox? outbox,
  }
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
  return (BankStatementRepository(client, outbox: outbox), dio, adapter);
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final ResponseBody Function(RequestOptions request) _handler;
  RequestOptions? lastRequest;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}
