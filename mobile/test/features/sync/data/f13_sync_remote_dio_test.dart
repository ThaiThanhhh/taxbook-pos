import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/features/sync/data/drift_outbox_store.dart';
import 'package:dt13_pos/features/sync/data/fake_sync_remote.dart';
import 'package:dt13_pos/features/sync/data/sync_providers.dart';
import 'package:dt13_pos/features/sync/data/sync_remote_dio.dart';
import 'package:dt13_pos/features/sync/domain/outbox_worker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _key = '019ab000-0000-7000-8000-000000000001';
const _token = 'f13-test-token';
const _body = <String, Object>{
  'temp_number': 'A1-261124-0001',
  'items': [
    {'product_id': 'com-tam', 'quantity': 2, 'unit_price_vnd': 35000},
  ],
  'discount_vnd': 0,
  'payment_method': 'cash',
  'created_at': '2026-11-24T03:00:00.000Z',
};
const _env = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'https://pos.test/api/v1',
  ordersPath: '/v1/orders',
  enableHttpLog: false,
);

final class _FakeClock implements Clock {
  DateTime time = DateTime.utc(2026, 11, 24, 3);

  @override
  DateTime nowUtc() => time;
}

final class _FakeTokenStorage implements TokenStorage {
  @override
  Future<String?> readAccessToken() async => _token;

  @override
  Future<void> saveAccessToken(String token) async {}

  @override
  Future<void> clear() async {}
}

typedef _Request = ({RequestOptions options, String body});

final class _Adapter implements HttpClientAdapter {
  _Adapter(this.reply);

  final ResponseBody Function(_Request) reply;
  final requests = <_Request>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = BytesBuilder();
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.add(chunk);
      }
    }
    final request = (options: options, body: utf8.decode(bytes.takeBytes()));
    requests.add(request);
    return reply(request);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, Object> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Dio _dio(_Adapter adapter, AppEnv env) {
  final dio = Dio(BaseOptions(baseUrl: env.apiBaseUrl));
  dio.httpClientAdapter = adapter;
  addTearDown(dio.close);
  return dio;
}

Future<({AppDatabase db, _FakeClock clock, OutboxWorker worker})> _setup(
  _Adapter adapter,
) async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final clock = _FakeClock();
  final now = outboxIso(clock.time);
  await db.insertOutboxEntry(
    OutboxCompanion.insert(
      idempotencyKey: _key,
      payloadJson: jsonEncode(_body),
      state: OutboxState.pending.dbValue,
      createdAt: now,
      updatedAt: now,
    ),
  );
  // Giữ wiring thật từ provider sync sang ApiClient, chỉ thay tầng HTTP.
  final client = ApiClient(
    env: _env,
    tokenStorage: _FakeTokenStorage(),
    dio: _dio(adapter, _env),
  );
  final container = ProviderContainer.test(
    overrides: [
      appEnvProvider.overrideWithValue(_env),
      apiClientProvider.overrideWithValue(client),
    ],
  );
  final worker = OutboxWorker(
    store: DriftOutboxStore(db),
    remote: container.read(syncRemoteProvider),
    clock: clock,
    random: Random(13),
  );
  return (db: db, clock: clock, worker: worker);
}

Future<OutboxRow> _onlyRow(AppDatabase db) => db.select(db.outbox).getSingle();

String? _requestKey(_Request request) =>
    request.options.headers['Idempotency-Key'] as String?;

void main() {
  test('f13_201', () async {
    final adapter = _Adapter((_) => _json(201, {'id': 'server-order'}));
    final fixture = await _setup(adapter);

    final result = await fixture.worker.run();
    final request = adapter.requests.single;
    expect(request.options.method, 'POST');
    expect(request.options.uri.toString(), 'https://pos.test/v1/orders');
    expect(request.options.contentType, Headers.jsonContentType);
    expect(_requestKey(request), _key);
    expect(jsonDecode(request.body), _body);
    expect(result.outcomes.single.statusCode, 201);
    final row = await _onlyRow(fixture.db);
    expect(row.state, 'done');
    expect(row.lastErrorCode, isNull);
  });

  test('f13_200_same_key', () async {
    final created = <String, String>{};
    var createCount = 0;
    final adapter = _Adapter((request) {
      final key = _requestKey(request)!;
      final existing = created[key];
      if (existing != null) return _json(200, {'id': existing});
      final id = 'server-${++createCount}';
      created[key] = id;
      // Server đã tạo đơn, nhưng app không nhận được phản hồi lần đầu.
      throw DioException.receiveTimeout(
        timeout: const Duration(seconds: 1),
        requestOptions: request.options,
      );
    });
    final fixture = await _setup(adapter);

    await fixture.worker.run();
    final failed = await _onlyRow(fixture.db);
    expect(failed.state, 'failed_retryable');
    expect(failed.lastErrorCode, 'timeout');
    fixture.clock.time = DateTime.parse(failed.nextAttemptAt!);
    final result = await fixture.worker.run();

    expect(adapter.requests.map(_requestKey), [_key, _key]);
    expect(
      adapter.requests.map((r) => r.body),
      List.filled(2, jsonEncode(_body)),
    );
    expect(createCount, 1);
    expect(result.outcomes.single.statusCode, 200);
    final done = await _onlyRow(fixture.db);
    expect(done.state, 'done');
    expect(done.attemptCount, 2);
    expect(done.lastErrorCode, isNull);
    expect(done.nextAttemptAt, isNull);
  });

  test('f13_500', () async {
    final fixture = await _setup(_Adapter((_) => _json(500, {})));
    await fixture.worker.run();

    final row = await _onlyRow(fixture.db);
    expect(row.state, 'failed_retryable');
    expect(row.lastErrorCode, 'http_500');
    expect(row.nextAttemptAt, isNotNull);
  });

  test('f13_422', () async {
    final fixture = await _setup(
      _Adapter((_) => _json(422, {'retryable': true})),
    );
    await fixture.worker.run();

    final row = await _onlyRow(fixture.db);
    expect(row.state, 'failed_permanent');
    expect(row.lastErrorCode, 'http_422');
    expect(row.nextAttemptAt, isNull);
  });

  test('f13_problem_not_retryable', () async {
    final fixture = await _setup(
      _Adapter((_) => _json(500, {'retryable': false})),
    );
    await fixture.worker.run();

    final row = await _onlyRow(fixture.db);
    expect(row.state, 'failed_permanent');
    expect(row.lastErrorCode, 'http_500');
  });

  test('f13_socket', () async {
    final fixture = await _setup(
      _Adapter((_) => throw const SocketException('test network error')),
    );
    await fixture.worker.run();

    final row = await _onlyRow(fixture.db);
    expect(row.state, 'failed_retryable');
    expect(row.lastErrorCode, 'network');
  });

  group('f13_garbage_body', () {
    for (final status in [201, 422, 500]) {
      test('HTTP $status với HTML', () async {
        final fixture = await _setup(
          _Adapter(
            (_) => ResponseBody.fromString(
              '<html>Proxy error</html>',
              status,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            ),
          ),
        );
        final result = await fixture.worker.run();

        final row = await _onlyRow(fixture.db);
        expect(result.outcomes.single.statusCode, status);
        expect(row.state, 'failed_retryable');
        expect(row.lastErrorCode, 'UNPARSEABLE');
        expect(row.nextAttemptAt, isNotNull);
      });
    }
  });

  test('f13_no_header_log', () async {
    const env = AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: 'https://pos.test',
      ordersPath: '/v1/orders',
      enableHttpLog: true,
    );
    final log = <String>[];
    final adapter = _Adapter(
      (_) => _json(201, {'echo': 'Authorization: Bearer $_token'}),
    );
    final client = ApiClient(
      env: env,
      tokenStorage: _FakeTokenStorage(),
      dio: _dio(adapter, env),
      httpLog: log.add,
    );
    final remote = SyncRemoteDio(client: client, env: env);
    await remote.send(jsonEncode(_body), _key);

    final request = adapter.requests.single;
    expect(request.options.headers['Authorization'], 'Bearer $_token');
    expect(log, ['HTTP POST', 'HTTP status=201']);
    final output = log.join('\n');
    expect(output, isNot(contains('Authorization')));
    expect(output, isNot(contains('Bearer')));
    expect(output, isNot(contains(_token)));
    expect(output, isNot(contains(_key)));
  });

  test('f13_prod_invalid_url_fails_startup_and_never_sends', () async {
    for (final baseUrl in ['', '  ', 'https://api.EXAMPLE.com/api/v1']) {
      final env = AppEnv(
        flavor: Flavor.prod,
        apiBaseUrl: baseUrl,
        ordersPath: '/v1/orders',
        enableHttpLog: true,
        enableFakeSync: true,
      );
      expect(env.validateForStartup, throwsStateError);
      final adapter = _Adapter((_) => _json(201, {}));
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final client = ApiClient(
        env: env,
        tokenStorage: _FakeTokenStorage(),
        dio: dio,
      );
      final remote = SyncRemoteDio(client: client, env: env);
      await expectLater(remote.send(jsonEncode(_body), _key), throwsStateError);
      expect(adapter.requests, isEmpty);
    }
  });

  test('f13_fake_only_when_dev_and_enabled', () async {
    for (final flavor in Flavor.values) {
      for (final enabled in [false, true]) {
        final container = ProviderContainer.test(
          overrides: [
            appEnvProvider.overrideWithValue(
              AppEnv(
                flavor: flavor,
                apiBaseUrl: 'https://pos.test',
                ordersPath: '/v1/orders',
                enableHttpLog: false,
                enableFakeSync: enabled,
              ),
            ),
          ],
        );
        final remote = container.read(syncRemoteProvider);
        if (flavor == Flavor.dev && enabled) {
          expect(remote, isA<FakeSyncRemote>());
          expect((await remote.send(jsonEncode(_body), _key)).statusCode, 201);
          expect((await remote.send(jsonEncode(_body), _key)).statusCode, 200);
        } else {
          expect(remote, isA<SyncRemoteDio>());
        }
      }
    }
  });
}
