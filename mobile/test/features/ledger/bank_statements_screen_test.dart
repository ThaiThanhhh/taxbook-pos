import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/ledger/data/bank_statement_repository.dart';
import 'package:dt13_pos/features/ledger/domain/bank_statement_model.dart';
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

  testWidgets('chỉ hiển thị nút Chọn tệp CSV và không còn nút Dùng CSV mẫu', (
    tester,
  ) async {
    final (repo, _) = _buildRepo((options) => _json({'items': <Object>[]}));

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    expect(find.text('Chọn tệp CSV'), findsOneWidget);
    expect(find.text('Dùng CSV mẫu'), findsNothing);
  });

  group('formatBankImportMessage', () {
    test('thông báo rõ khi tệp CSV đã được nhập trước đó (0 mới, 0 lỗi)', () {
      const result = BankImportResult(
        importedCount: 0,
        errorCount: 0,
        isOfflineFallback: false,
      );
      expect(
        formatBankImportMessage(result),
        'Tệp sao kê này đã được nhập trước đó (không tạo trùng giao dịch).',
      );
    });

    test('hiển thị số dòng đã nhập và cần xác nhận khi có dòng mới', () {
      const result = BankImportResult(
        importedCount: 5,
        errorCount: 5,
        isOfflineFallback: false,
      );
      expect(
        formatBankImportMessage(result),
        'Đã nhập 5 dòng; 5 dòng cần xác nhận.',
      );
    });

    test('hiển thị thông báo ngoại tuyến khi offline fallback', () {
      const result = BankImportResult(
        importedCount: 0,
        errorCount: 0,
        isOfflineFallback: true,
      );
      expect(
        formatBankImportMessage(result),
        'Đang ngoại tuyến: chưa thể tải tệp lên lúc này.',
      );
    });
  });

  group('normalizeBankCsvBytes', () {
    test(
      'giữ nguyên 100% byte gốc cho tệp CSV hợp lệ dùng CRLF để không đổi hash khi nhập lặp',
      () {
        const csvText =
            'txn_date,amount_vnd,description\r\n'
            '2026-12-20,1250000,"Thanh toan; dot 1"\r\n'
            '2026-12-21,-350000,Mua vat tu\r\n';
        final rawBytes = Uint8List.fromList(utf8.encode(csvText));

        final first = normalizeBankCsvBytes(rawBytes);
        final second = normalizeBankCsvBytes(rawBytes);

        expect(first, equals(rawBytes));
        expect(second, equals(rawBytes));
      },
    );

    test(
      'đổi phân cách dấu chấm phẩy của Excel nhưng giữ nguyên dấu ; bên trong quote và giữ CRLF',
      () {
        const excelCsv =
            'txn_date;amount_vnd;description\r\n'
            '25/12/2026;1250000;"Thanh toan; dot 1"\r\n'
            '12/26/2026;-350000;Mua hang, dot 2\r\n';
        final rawBytes = Uint8List.fromList(utf8.encode(excelCsv));

        final normalized = utf8.decode(normalizeBankCsvBytes(rawBytes));

        expect(
          normalized,
          'txn_date,amount_vnd,description\r\n'
          '2026-12-25,1250000,"Thanh toan; dot 1"\r\n'
          '2026-12-26,-350000,"Mua hang, dot 2"\r\n',
        );
      },
    );

    test('không tự đoán ngày mơ hồ (cả hai vế <= 12 và khác nhau)', () {
      const ambiguousCsv =
          'txn_date,amount_vnd,description\r\n'
          '03/04/2026,200000,Chuyen khoan\r\n';
      final rawBytes = Uint8List.fromList(utf8.encode(ambiguousCsv));

      final result = normalizeBankCsvBytes(rawBytes);

      expect(result, equals(rawBytes));
      expect(utf8.decode(result), contains('03/04/2026'));
    });

    test(
      'gỡ UTF-8 BOM, chuẩn hóa ngày rõ ràng và giữ nguyên ngày sai lịch',
      () {
        const bomCsv =
            '\uFEFFtxn_date,amount_vnd,description\r\n'
            '05/05/2026,100000,Trung ngay thang\r\n'
            '31/02/2026,200000,Ngay sai lich\r\n';
        final rawBytes = Uint8List.fromList(utf8.encode(bomCsv));

        final normalized = utf8.decode(normalizeBankCsvBytes(rawBytes));

        expect(
          normalized,
          'txn_date,amount_vnd,description\r\n'
          '2026-05-05,100000,Trung ngay thang\r\n'
          '31/02/2026,200000,Ngay sai lich\r\n',
        );
      },
    );

    test(
      'giữ nguyên 100% byte gốc cho CSV có mô tả xuống dòng trong dấu quote (không đổi nội dung hay SHA-256)',
      () {
        const multilineCsv =
            'txn_date,amount_vnd,description\r\n'
            '2026-12-20,1250000,"Chuyen tien\r\n'
            '25/12/2026, hoa don; dot 1"\r\n'
            '2026-12-21,-350000,"Mua hang\n'
            'chi tiet ""dac biet"""\r\n';
        final rawBytes = Uint8List.fromList(utf8.encode(multilineCsv));

        final normalized = normalizeBankCsvBytes(rawBytes);

        expect(normalized, equals(rawBytes));
        expect(utf8.decode(normalized), multilineCsv);
      },
    );

    test(
      'chuẩn hóa CSV dấu chấm phẩy có mô tả xuống dòng trong dấu quote mà không cắt dòng hay đổi nội dung quote',
      () {
        const excelMultilineCsv =
            'txn_date;amount_vnd;description\r\n'
            '25/12/2026;1250000;"Chuyen tien\r\n'
            '26/12/2026; hoa don 1"\r\n';
        final rawBytes = Uint8List.fromList(utf8.encode(excelMultilineCsv));

        final normalized = utf8.decode(normalizeBankCsvBytes(rawBytes));

        expect(
          normalized,
          'txn_date,amount_vnd,description\r\n'
          '2026-12-25,1250000,"Chuyen tien\r\n'
          '26/12/2026; hoa don 1"\r\n',
        );
      },
    );
  });
}
