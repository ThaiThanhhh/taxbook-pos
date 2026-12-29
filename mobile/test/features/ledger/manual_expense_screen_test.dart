import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/presentation/manual_expense_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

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

(LedgerRepository, _FakeAdapter) _buildRepo(_Handler handler) {
  final adapter = _FakeAdapter(handler);
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = adapter;
  final api = ApiClient(
    env: _env,
    tokenStorage: InMemoryTokenStorage(),
    dio: dio,
  );
  return (LedgerRepository(api), adapter);
}

Widget _buildApp({
  required LedgerRepository repository,
  DateTime? initialDate,
}) {
  final router = GoRouter(
    initialLocation: AppRoutes.reports,
    routes: [
      GoRoute(
        path: AppRoutes.reports,
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: const Text('Báo cáo kinh doanh')),
          body: Center(
            child: ElevatedButton(
              onPressed: () => context.push(AppRoutes.manualExpense),
              child: const Text('Mở nhập chi phí tay'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.manualExpense,
        builder: (_, _) => ManualExpenseScreen(initialDate: initialDate),
      ),
    ],
  );

  return ProviderScope(
    overrides: [ledgerRepositoryProvider.overrideWithValue(repository)],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  testWidgets(
    'mở từ Báo cáo kinh doanh và bấm mũi tên quay lại trở về trang Báo cáo',
    (tester) async {
      final (repo, _) = _buildRepo((_) => _json({'id': 'exp-1'}, status: 201));

      await tester.pumpWidget(
        _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mở nhập chi phí tay'));
      await tester.pumpAndSettle();

      expect(find.text('Nhập chi phí tay'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);
      expect(find.text('Tên danh mục khác *'), findsNothing);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();

      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
    },
  );

  testWidgets(
    'ẩn ô tự nhập khi chọn chip sẵn và hiện ô Tên danh mục khác khi chọn Khác',
    (tester) async {
      final (repo, adapter) = _buildRepo(
        (_) => _json({'id': 'exp-other', 'confirmed': true}, status: 201),
      );

      await tester.pumpWidget(
        _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở nhập chi phí tay'));
      await tester.pumpAndSettle();

      expect(find.text('Tên danh mục khác *'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Khác'));
      await tester.pumpAndSettle();

      expect(find.text('Tên danh mục khác *'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số tiền *'),
        '150000',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Tên danh mục khác *'),
        'Mua bao bì',
      );
      await tester.tap(find.text('Lưu chi phí'));
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.data, {
        'date': '2026-12-24',
        'amount_vnd': 150000,
        'category': 'Mua bao bì',
        'source': 'MANUAL',
        'payment_method': 'CASH',
      });
    },
  );

  testWidgets(
    'hiện cảnh báo khi thanh toán tiền mặt từ 5.000.000 ₫ và ẩn khi chọn Chuyển khoản',
    (tester) async {
      final (repo, _) = _buildRepo((_) => _json({'id': 'exp-1'}, status: 201));

      await tester.pumpWidget(
        _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở nhập chi phí tay'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Khoản chi tiền mặt từ 5.000.000 ₫ trở lên'),
        findsNothing,
      );

      final amountField = find.widgetWithText(TextFormField, 'Số tiền *');
      await tester.enterText(amountField, '5000000');
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Khoản chi tiền mặt từ 5.000.000 ₫ trở lên'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Chuyển khoản'));
      await tester.tap(find.text('Chuyển khoản'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Khoản chi tiền mặt từ 5.000.000 ₫ trở lên'),
        findsNothing,
      );
    },
  );

  testWidgets('báo lỗi validate khi chưa nhập số tiền hợp lệ', (tester) async {
    final (repo, adapter) = _buildRepo(
      (_) => _json({'id': 'exp-1'}, status: 201),
    );

    await tester.pumpWidget(
      _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mở nhập chi phí tay'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lưu chi phí'));
    await tester.pumpAndSettle();

    expect(find.text('Vui lòng nhập số tiền lớn hơn 0'), findsOneWidget);
    expect(adapter.requests, isEmpty);
  });

  testWidgets(
    'gửi POST /expenses, giữ nguyên Idempotency-Key khi retry và quay lại Báo cáo khi thành công',
    (tester) async {
      var attempt = 0;
      final (repo, adapter) = _buildRepo((options) {
        attempt++;
        if (attempt == 1) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return _json({'id': 'exp-manual-99', 'confirmed': true}, status: 201);
      });

      await tester.pumpWidget(
        _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở nhập chi phí tay'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số tiền *'),
        '350000',
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Điện / Nước'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nhà cung cấp / Người nhận'),
        'EVN HCMC',
      );

      final submitBtn = find.text('Lưu chi phí');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Cần kết nối mạng để ghi sổ chi phí.'), findsOneWidget);
      expect(adapter.requests, hasLength(1));

      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(2));
      expect(
        adapter.requests[0].headers['Idempotency-Key'],
        adapter.requests[1].headers['Idempotency-Key'],
      );
      expect(adapter.requests[1].data, {
        'date': '2026-12-24',
        'amount_vnd': 350000,
        'category': 'Điện / Nước',
        'vendor': 'EVN HCMC',
        'source': 'MANUAL',
        'payment_method': 'CASH',
      });
      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
    },
  );

  testWidgets(
    'gửi payment_method BANK_TRANSFER và đổi Idempotency-Key khi đổi phương thức thanh toán giữa hai lần thử',
    (tester) async {
      var attempt = 0;
      final (repo, adapter) = _buildRepo((options) {
        attempt++;
        if (attempt == 1) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return _json({'id': 'exp-bank-1', 'confirmed': true}, status: 201);
      });

      await tester.pumpWidget(
        _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở nhập chi phí tay'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số tiền *'),
        '5000000',
      );
      await tester.pumpAndSettle();

      final submitBtn = find.text('Lưu chi phí');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests[0].data, {
        'date': '2026-12-24',
        'amount_vnd': 5000000,
        'category': 'Nhập hàng',
        'source': 'MANUAL',
        'payment_method': 'CASH',
      });

      await tester.ensureVisible(find.text('Chuyển khoản'));
      await tester.tap(find.text('Chuyển khoản'));
      await tester.pumpAndSettle();

      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(2));
      expect(
        adapter.requests[1].headers['Idempotency-Key'],
        isNot(adapter.requests[0].headers['Idempotency-Key']),
      );
      expect(adapter.requests[1].data, {
        'date': '2026-12-24',
        'amount_vnd': 5000000,
        'category': 'Nhập hàng',
        'source': 'MANUAL',
        'payment_method': 'BANK_TRANSFER',
      });
      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
    },
  );

  testWidgets(
    'giữ Idempotency-Key theo từng payload đang chờ xác nhận: CASH mất phản hồi -> BANK_TRANSFER lỗi -> quay lại CASH dùng đúng key cũ',
    (tester) async {
      var attempt = 0;
      final (repo, adapter) = _buildRepo((options) {
        attempt++;
        if (attempt == 1) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.receiveTimeout,
          );
        }
        if (attempt == 2) {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
          );
        }
        return _json({'id': 'exp-cash-reused', 'confirmed': true}, status: 201);
      });

      await tester.pumpWidget(
        _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở nhập chi phí tay'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Số tiền *'),
        '5000000',
      );
      await tester.pumpAndSettle();

      final submitBtn = find.text('Lưu chi phí');

      // Lần 1: CASH mất phản hồi -> sinh keyCash.
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(1));

      // Lần 2: đổi sang BANK_TRANSFER -> sinh keyBank mới, gặp lỗi mạng.
      await tester.ensureVisible(find.text('Chuyển khoản'));
      await tester.tap(find.text('Chuyển khoản'));
      await tester.pumpAndSettle();
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();
      expect(adapter.requests, hasLength(2));

      // Lần 3: đổi quay lại CASH -> phải tái sử dụng đúng keyCash của lần 1.
      await tester.ensureVisible(find.text('Tiền mặt'));
      await tester.tap(find.text('Tiền mặt'));
      await tester.pumpAndSettle();
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(3));
      final keyCashFirst = adapter.requests[0].headers['Idempotency-Key'];
      final keyBank = adapter.requests[1].headers['Idempotency-Key'];
      final keyCashRetry = adapter.requests[2].headers['Idempotency-Key'];

      expect(keyCashFirst, isNotNull);
      expect(keyBank, isNotNull);
      expect(keyBank, isNot(keyCashFirst));
      expect(keyCashRetry, keyCashFirst);
      expect(adapter.requests[2].data, {
        'date': '2026-12-24',
        'amount_vnd': 5000000,
        'category': 'Nhập hàng',
        'source': 'MANUAL',
        'payment_method': 'CASH',
      });
      expect(find.text('Báo cáo kinh doanh'), findsOneWidget);
    },
  );

  testWidgets(
    'chặn phần thập phân, số âm, ký pháp mũ và số vượt trần ở form M-52 (không gửi POST /expenses)',
    (tester) async {
      final (repo, adapter) = _buildRepo(
        (_) => _json({'id': 'exp-bad', 'confirmed': true}, status: 201),
      );

      await tester.pumpWidget(
        _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mở nhập chi phí tay'));
      await tester.pumpAndSettle();

      final amountField = find.widgetWithText(TextFormField, 'Số tiền *');
      final submitBtn = find.text('Lưu chi phí');

      for (final badInput in const [
        '100.5',
        '-100',
        '1e20',
        '9007199254740992',
        '0.500',
        '100₫5',
        '1 2',
        '100₫₫',
        '₫100',
        '0',
      ]) {
        await tester.enterText(amountField, badInput);
        await tester.pumpAndSettle();
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Nhập số tiền nguyên VND hợp lệ'),
          findsOneWidget,
          reason: 'Phải chặn giá trị sai "$badInput"',
        );
        expect(
          adapter.requests,
          isEmpty,
          reason: 'Không được gửi POST /expenses cho "$badInput"',
        );
      }
    },
  );

  testWidgets(
    'giữ nguyên 9007199254740990, 9007199254740991 và dấu phân nhóm hợp lệ trong payload POST /expenses',
    (tester) async {
      for (final entry in const [
        ('9007199254740990', 9007199254740990),
        ('9007199254740991', 9007199254740991),
        ('  350.000 ₫  ', 350000),
      ]) {
        final (repo, adapter) = _buildRepo(
          (_) => _json({'id': 'exp-ok', 'confirmed': true}, status: 201),
        );

        await tester.pumpWidget(
          _buildApp(repository: repo, initialDate: DateTime(2026, 12, 24)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mở nhập chi phí tay'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Số tiền *'),
          entry.$1,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lưu chi phí'));
        await tester.pumpAndSettle();

        expect(adapter.requests, hasLength(1));
        expect(adapter.requests.single.data, {
          'date': '2026-12-24',
          'amount_vnd': entry.$2,
          'category': 'Nhập hàng',
          'source': 'MANUAL',
          'payment_method': 'CASH',
        });
      }
    },
  );
}
