import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/assistant/data/assistant_providers.dart';
import 'package:dt13_pos/features/assistant/data/assistant_repository.dart';
import 'package:dt13_pos/features/assistant/presentation/assistant_chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shows title, welcome message, and suggested questions', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());

    expect(find.text('Trợ lý AI thuế HKDN'), findsOneWidget);
    expect(find.textContaining('Trợ lý AI thuế HKDN 2026'), findsOneWidget);
    expect(find.text('Doanh thu dưới 1 tỷ đóng thuế gì?'), findsOneWidget);
    expect(find.text('Thuế suất từng ngành nghề 2026'), findsOneWidget);
    expect(find.text('Cách ghi sổ hóa đơn OCR'), findsOneWidget);
  });

  testWidgets('suggestion sends question and displays answer source', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.tap(find.text('Doanh thu dưới 1 tỷ đóng thuế gì?'));
    await tester.pumpAndSettle();

    expect(find.text('Doanh thu dưới 1 tỷ đóng thuế gì?'), findsNWidgets(2));
    expect(find.text('Câu trả lời kiểm thử.'), findsOneWidget);
    expect(find.text('Nguồn: LAW • HKDN-2026-BR06'), findsOneWidget);
  });

  testWidgets('text field submits a question using the send button', (
    tester,
  ) async {
    await tester.pumpWidget(_buildApp());
    await tester.enterText(
      find.byType(TextField),
      'Thuế suất từng ngành nghề 2026',
    );
    await tester.tap(find.byTooltip('Gửi câu hỏi'));
    await tester.pumpAndSettle();

    expect(find.text('Thuế suất từng ngành nghề 2026'), findsNWidgets(2));
    expect(find.text('Câu trả lời kiểm thử.'), findsOneWidget);
    expect(find.text('Nguồn: LAW • HKDN-2026-RATES'), findsOneWidget);
  });

  testWidgets('saves a chat and restores it from chat history', (tester) async {
    await tester.pumpWidget(_buildApp());
    await tester.tap(find.text('Doanh thu dưới 1 tỷ đóng thuế gì?'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Xóa hội thoại'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Lịch sử chat'));
    await tester.pumpAndSettle();

    expect(find.text('Doanh thu dưới 1 tỷ đóng thuế gì?'), findsNWidgets(2));
    await tester.tap(find.text('Doanh thu dưới 1 tỷ đóng thuế gì?').last);
    await tester.pumpAndSettle();

    expect(find.text('Câu trả lời kiểm thử.'), findsOneWidget);
  });

  testWidgets('tự điền câu hỏi ngữ cảnh hóa đơn khi truyền initialQuestion', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AssistantChatScreen(
            initialQuestion: 'Kiểm tra hóa đơn MST 0123456789 giúp tôi',
          ),
        ),
      ),
    );

    expect(
      find.text('Đã điền sẵn thông tin hóa đơn để hỏi Trợ lý AI.'),
      findsOneWidget,
    );
    expect(
      find.text('Kiểm tra hóa đơn MST 0123456789 giúp tôi'),
      findsOneWidget,
    );
  });

  test('routeForSourceScreen ánh xạ đủ các màn hình AI trả về (UC-16)', () {
    expect(routeForSourceScreen('M-50'), AppRoutes.ledger);
    expect(routeForSourceScreen('M-60'), AppRoutes.dailyProfit);
    expect(routeForSourceScreen('M-61'), AppRoutes.cashflow);
    expect(routeForSourceScreen('M-70'), AppRoutes.tax);
    expect(routeForSourceScreen('M-71'), AppRoutes.tax);
    expect(routeForSourceScreen('M-74'), AppRoutes.notifications);
    expect(routeForSourceScreen('M-90'), AppRoutes.settings);
    expect(routeForSourceScreen(null), isNull);
    expect(routeForSourceScreen(''), isNull);
  });

  testWidgets('chạm vào _SourceChip có screen M-61 mở đúng màn Dòng tiền', (
    tester,
  ) async {
    final adapter = _FakeHttpClientAdapter((request) {
      return ResponseBody.fromString(
        jsonEncode({
          'answer': 'Dòng tiền hôm nay dương 500.000 ₫.',
          'sources': [
            {
              'type': 'CASHFLOW',
              'id': 'cf-2026-12-30',
              'label': 'Dòng tiền hôm nay',
              'screen': 'M-61',
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
      ..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final repository = AssistantRepository(
      ApiClient(
        env: const AppEnv(
          flavor: Flavor.dev,
          apiBaseUrl: 'https://example.test/api/v1',
          enableHttpLog: false,
        ),
        tokenStorage: InMemoryTokenStorage(),
        dio: dio,
      ),
    );
    final router = GoRouter(
      initialLocation: AppRoutes.assistant,
      routes: [
        GoRoute(
          path: AppRoutes.assistant,
          builder: (_, _) => const AssistantChatScreen(),
        ),
        GoRoute(
          path: AppRoutes.cashflow,
          builder: (_, _) =>
              const Scaffold(body: Center(child: Text('Màn Dòng tiền M-61'))),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [assistantRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Dòng tiền hôm nay?');
    await tester.tap(find.byTooltip('Gửi câu hỏi'));
    await tester.pumpAndSettle();

    expect(find.text('Nguồn: Dòng tiền hôm nay'), findsOneWidget);
    await tester.tap(find.text('Nguồn: Dòng tiền hôm nay'));
    await tester.pumpAndSettle();

    expect(find.text('Màn Dòng tiền M-61'), findsOneWidget);
  });
}

Widget _buildApp() {
  final adapter = _FakeHttpClientAdapter((request) {
    final requestData = request.data;
    final Object? decoded = requestData is String
        ? jsonDecode(requestData)
        : requestData;
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Expected JSON request payload.');
    }
    final question = decoded['question'] as String;

    return ResponseBody.fromString(
      jsonEncode({
        'answer': 'Câu trả lời kiểm thử.',
        'sources': [
          {
            'type': 'LAW',
            'id': question.toLowerCase().contains('thuế suất')
                ? 'HKDN-2026-RATES'
                : 'HKDN-2026-BR06',
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  });
  final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
  dio.httpClientAdapter = adapter;
  final repository = AssistantRepository(
    ApiClient(
      env: const AppEnv(
        flavor: Flavor.dev,
        apiBaseUrl: 'https://example.test/api/v1',
        enableHttpLog: false,
      ),
      tokenStorage: InMemoryTokenStorage(),
      dio: dio,
    ),
  );

  return ProviderScope(
    overrides: [assistantRepositoryProvider.overrideWithValue(repository)],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: const AssistantChatScreen(),
    ),
  );
}

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.respond);

  final ResponseBody Function(RequestOptions request) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}
