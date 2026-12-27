import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/ledger/data/bank_statement_repository.dart';
import 'package:dt13_pos/features/ledger/presentation/bank_statements_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handler = ResponseBody Function(RequestOptions options);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final _Handler _handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

const _env = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost',
  enableHttpLog: false,
);

ResponseBody _json(Object body, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

(BankStatementRepository, _FakeAdapter) _buildRepo(_Handler handler) {
  final adapter = _FakeAdapter(handler);
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = adapter;
  final api = ApiClient(
    env: _env,
    tokenStorage: InMemoryTokenStorage(),
    dio: dio,
  );
  return (BankStatementRepository(api), adapter);
}

Widget _buildScreen(BankStatementRepository repository) {
  return ProviderScope(
    overrides: [bankStatementRepositoryProvider.overrideWithValue(repository)],
    child: const MaterialApp(home: BankStatementsScreen()),
  );
}

void main() {
  testWidgets(
    'hiển thị danh sách khớp tự động, chuyển tab Cần xác nhận và chốt khớp thành công',
    (tester) async {
      final (repo, adapter) = _buildRepo((options) {
        if (options.path == '/bank-statements/matches') {
          final status = options.queryParameters['status'];
          if (status == 'MATCHED') {
            return _json({
              'items': [
                {
                  'id': 'bank-1',
                  'txn_date': '2026-12-20',
                  'amount_vnd': 1250000,
                  'description': 'Chuyển khoản đơn hàng #01',
                  'status': 'MATCHED',
                  'matched_ledger_id': 'led-1',
                  'suggested_entry_title': 'Bán hàng',
                },
              ],
            });
          }
          return _json({
            'items': [
              {
                'id': 'bank-2',
                'txn_date': '2026-12-21',
                'amount_vnd': -350000,
                'description': 'Thanh toán vật tư',
                'status': 'UNMATCHED',
                'suggested_ledger_id': 'led-2',
                'suggested_entry_title': 'Chi phí vật tư',
              },
            ],
          });
        }
        if (options.path == '/bank-statements/bank-2/match') {
          return _json({
            'id': 'bank-2',
            'txn_date': '2026-12-21',
            'amount_vnd': -350000,
            'description': 'Thanh toán vật tư',
            'status': 'MATCHED',
            'matched_ledger_id': 'led-2',
          });
        }
        return _json({});
      });

      await tester.pumpWidget(_buildScreen(repo));
      await tester.pumpAndSettle();

      expect(find.text('Sao kê & Đối soát'), findsOneWidget);
      expect(find.text('Chuyển khoản đơn hàng #01'), findsOneWidget);
      expect(find.text('Bỏ khớp'), findsOneWidget);

      await tester.tap(find.text('Cần xác nhận'));
      await tester.pumpAndSettle();

      expect(find.text('Thanh toán vật tư'), findsOneWidget);
      expect(find.text('Gợi ý: Chi phí vật tư'), findsOneWidget);

      await tester.tap(find.text('Chốt khớp'));
      await tester.pumpAndSettle();

      final matchRequest = adapter.requests.firstWhere(
        (r) => r.path == '/bank-statements/bank-2/match',
      );
      expect(matchRequest.data, {'action': 'CONFIRM', 'ledger_id': 'led-2'});
      expect(matchRequest.headers['Idempotency-Key'], isNotEmpty);
      expect(find.text('Đã chốt khớp.'), findsOneWidget);
    },
  );

  testWidgets('thử lại Chốt khớp sau lỗi mạng giữ nguyên Idempotency-Key cũ', (
    tester,
  ) async {
    var matchAttempts = 0;
    final (repo, adapter) = _buildRepo((options) {
      if (options.path == '/bank-statements/matches') {
        if (options.queryParameters['status'] == 'UNMATCHED') {
          return _json({
            'items': [
              {
                'id': 'bank-2',
                'txn_date': '2026-12-21',
                'amount_vnd': -350000,
                'description': 'Thanh toán vật tư',
                'status': 'UNMATCHED',
                'suggested_ledger_id': 'led-2',
              },
            ],
          });
        }
        return _json({'items': <Object>[]});
      }
      if (options.path == '/bank-statements/bank-2/match') {
        matchAttempts++;
        if (matchAttempts == 1) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return _json({
          'id': 'bank-2',
          'txn_date': '2026-12-21',
          'amount_vnd': -350000,
          'description': 'Thanh toán vật tư',
          'status': 'MATCHED',
          'matched_ledger_id': 'led-2',
        });
      }
      return _json({});
    });

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    expect(find.text('Chưa có dòng sao kê khớp tự động'), findsOneWidget);

    await tester.tap(find.text('Cần xác nhận'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Chốt khớp'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không thể cập nhật đối soát'), findsOneWidget);

    await tester.tap(find.text('Chốt khớp'));
    await tester.pumpAndSettle();

    final matchRequests = adapter.requests
        .where((r) => r.path == '/bank-statements/bank-2/match')
        .toList();
    expect(matchRequests, hasLength(2));
    expect(
      matchRequests[0].headers['Idempotency-Key'],
      matchRequests[1].headers['Idempotency-Key'],
    );
    expect(find.text('Đã chốt khớp.'), findsOneWidget);
  });

  testWidgets('bấm Dùng CSV mẫu gọi API import và báo số dòng đã nhập', (
    tester,
  ) async {
    final (repo, adapter) = _buildRepo((options) {
      if (options.path == '/bank-statements/import') {
        return _json({'imported': 2, 'unmatched': 1}, status: 201);
      }
      return _json({'items': <Object>[]});
    });

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dùng CSV mẫu'));
    await tester.pumpAndSettle();

    expect(
      adapter.requests.any((r) => r.path == '/bank-statements/import'),
      isTrue,
    );
    expect(find.text('Đã nhập 2 dòng; 1 dòng cần xác nhận.'), findsOneWidget);
  });
}
