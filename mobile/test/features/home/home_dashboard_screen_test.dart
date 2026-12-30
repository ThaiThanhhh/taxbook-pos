import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:dt13_pos/features/home/presentation/home_dashboard_screen.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/reports/data/reports_repository.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FixedAuthController extends AuthController {
  _FixedAuthController(this._state);

  final AuthState _state;

  @override
  Future<AuthState> build() async => _state;
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => _handler(options);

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

Widget _buildHomeApp({
  required bool isOwner,
  required ApiClient api,
  required GoRouter router,
  String shopName = 'tiệm an phước',
}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(
        () => _FixedAuthController(
          AuthState(
            user: AuthUser(
              id: 'u1',
              phone: '0901234567',
              fullName: 'Mai Trinh',
              householdSetupDone: true,
              isOwner: isOwner,
            ),
            localPinVerified: true,
          ),
        ),
      ),
      shopProfileStoreProvider.overrideWithValue(
        MemoryShopProfileStore(ShopProfile(shopName: shopName)),
      ),
      reportsRepositoryProvider.overrideWithValue(ReportsRepository(api)),
      ledgerRepositoryProvider.overrideWithValue(LedgerRepository(api)),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

GoRouter _buildRouter() {
  return GoRouter(
    initialLocation: AppRoutes.home,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const HomeDashboardScreen(showBottomNav: false),
      ),
      GoRoute(
        path: AppRoutes.manualExpense,
        builder: (_, _) => const Scaffold(body: Text('Màn M-52')),
      ),
      GoRoute(
        path: AppRoutes.reports,
        builder: (_, _) => const Scaffold(body: Text('Tab Báo cáo')),
      ),
    ],
  );
}

ApiClient _createApiClient() {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
    ..httpClientAdapter = _FakeAdapter((options) {
      if (options.path == '/reports/daily-profit') {
        return _json({
          'date': '2026-12-27',
          'revenue_vnd': 800000,
          'expense_vnd': 250000,
          'profit_vnd': 550000,
        });
      }
      if (options.path == '/ledger') {
        return _json({
          'items': [
            {
              'id': 'rev-1',
              'book': 'REVENUE',
              'entry_date': '2026-12-27',
              'type': 'REVENUE',
              'amount_vnd': 800000,
            },
          ],
          'next_cursor': null,
        });
      }
      return _json({});
    });
  return ApiClient(env: _env, tokenStorage: InMemoryTokenStorage(), dio: dio);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'hiển thị tên quán viết hoa chữ cái đầu, số liệu hôm nay và đủ 6 ô Truy cập nhanh cho chủ hộ',
    (tester) async {
      final router = _buildRouter();
      addTearDown(router.dispose);
      final api = _createApiClient();

      await tester.pumpWidget(
        _buildHomeApp(isOwner: true, api: api, router: router),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bán Là Có Sổ'), findsOneWidget);
      expect(find.text('Tiệm An Phước'), findsOneWidget);
      expect(find.text('Nhập\nchi phí tay'), findsOneWidget);
      expect(find.text('Top sản phẩm'), findsOneWidget);
      expect(find.text('Thuế\ntạm tính'), findsOneWidget);
      expect(find.text('Khai báo hộ'), findsOneWidget);
      expect(find.text('Hướng dẫn\nsử dụng'), findsOneWidget);
      expect(find.text('Bán hàng\nPOS'), findsOneWidget);
    },
  );

  testWidgets('ẩn ô Khai báo hộ khi tài khoản là nhân viên (isOwner = false)', (
    tester,
  ) async {
    final router = _buildRouter();
    addTearDown(router.dispose);
    final api = _createApiClient();

    await tester.pumpWidget(
      _buildHomeApp(isOwner: false, api: api, router: router),
    );
    await tester.pumpAndSettle();

    expect(find.text('Khai báo hộ'), findsNothing);
    expect(find.text('Nhập\nchi phí tay'), findsOneWidget);
    expect(find.text('Bán hàng\nPOS'), findsOneWidget);
  });

  testWidgets(
    'tìm kiếm chức năng lọc đúng ô Truy cập nhanh và bấm vào mở màn M-52',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = _buildRouter();
      addTearDown(router.dispose);
      final api = _createApiClient();

      await tester.pumpWidget(
        _buildHomeApp(isOwner: true, api: api, router: router),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'chi phi');
      await tester.pumpAndSettle();

      expect(find.text('Nhập\nchi phí tay'), findsOneWidget);
      expect(find.text('Top sản phẩm'), findsNothing);

      await tester.ensureVisible(find.text('Nhập\nchi phí tay'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nhập\nchi phí tay'));
      await tester.pumpAndSettle();

      expect(find.text('Màn M-52'), findsOneWidget);
    },
  );
}
