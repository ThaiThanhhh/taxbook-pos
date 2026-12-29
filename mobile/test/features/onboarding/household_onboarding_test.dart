import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_onboarding.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/domain/household.dart';
import 'package:dt13_pos/features/onboarding/presentation/setup_done_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/welcome_screen.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _draft = BusinessSetupDraft(shopName: 'Draft', phone: '0900000000');

class _Sessions implements SessionStore, ScopedTokenStorage {
  AuthSession? current;
  bool rejectSave = false;
  @override
  Future<AuthSession?> read() async => current;
  @override
  Future<void> save(AuthSession session) async {
    if (rejectSave) throw const SessionStorageFailure();
    current = session;
  }

  @override
  Future<void> clear() async => current = null;
  @override
  Future<String?> readAccessToken() async => current?.accessToken;
  @override
  Future<void> saveAccessToken(String token) async =>
      throw StateError('partial write');
  @override
  Future<BearerSnapshot?> readBearer() async {
    final s = current;
    return s == null ? null : (access: s.accessToken, loginId: s.loginId);
  }
}

AuthSession _session({
  String id = 'a',
  bool done = false,
  String role = 'OWNER',
  int version = 1,
}) {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'sub': id,
        'household_id': 'home-$id',
        'role': role,
        'sid': version,
      }),
    ),
  );
  return AuthSession(
    accessToken: 'test.$payload.signature',
    refreshToken: 'fake-refresh-$version',
    expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    householdId: 'home-$id',
    role: role,
    user: AuthUser(
      id: id,
      phone: '0900000000',
      fullName: 'Owner',
      isOwner: role == 'OWNER',
      householdSetupDone: done,
    ),
  );
}

class _Shop implements ShopProfileStore {
  ShopProfile? current;
  bool fail = false;
  @override
  Future<ShopProfile?> load() async => current;
  @override
  Future<void> save(ShopProfile profile) async {
    if (fail) throw Exception('local write');
    current = profile;
  }

  @override
  Future<void> markSynced() async => throw StateError('unexpected sync');
}

class _Harness {
  final _store = _Sessions();
  late final ProviderContainer container;
  final methods = <String>[];
  final started = Completer<void>();
  Completer<void>? hold;
  bool timeout = false;
  bool complete = true;
  bool rotate = false;
  int? status;

  String home = 'home-a';
  int refreshes = 0;
  AuthController get controller =>
      container.read(authControllerProvider.notifier);
  bool get done =>
      container.read(authControllerProvider).value?.householdSetupDone == true;

  Future<void> init({
    AuthSession? initial,
    _Shop? shop,
    bool restart = false,
  }) async {
    if (!restart) FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      'onboarding.business_profile': 'invalid legacy',
    });
    final fixture = initial ?? _session();
    await _store.save(fixture);
    final pins = MemoryLocalPinStore();
    await pins.saveHash(fixture.user.phone, 'household-fixture-pin-hash');
    const env = AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: 'https://example.invalid/api/v1',
      enableHttpLog: false,
    );
    final raw = Dio(BaseOptions(baseUrl: env.apiBaseUrl));
    raw.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          if (request.path == '/auth/logout') {
            handler.resolve(
              Response<void>(requestOptions: request, statusCode: 204),
            );
            return;
          }
          expect(request.path, '/auth/refresh');
          refreshes++;
          final rotated = _session(version: 2);
          handler.resolve(
            Response<Object?>(
              requestOptions: request,
              statusCode: 200,
              data: {
                'access_token': rotated.accessToken,
                'refresh_token': rotated.refreshToken,
                'role': 'OWNER',
                'household_id': 'home-a',
                'expires_in': 900,
              },
            ),
          );
        },
      ),
    );
    container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(env),
        sessionStoreProvider.overrideWithValue(_store),
        localPinStoreProvider.overrideWithValue(pins),
        tokenStorageProvider.overrideWithValue(_store),
        authDioProvider.overrideWithValue(raw),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        if (shop != null) shopProfileStoreProvider.overrideWithValue(shop),
      ],
    );
    addTearDown(() {
      container.dispose();
      raw.close(force: true);
    });
    final restored = await container.read(authControllerProvider.future);
    expect(restored.localPinVerified, isFalse);
    // Household tests begin after the PIN screen succeeds. The real desktop
    // startup route and the correct/incorrect PIN paths have separate tests.
    controller.markLocalPinVerified(
      loginId: fixture.loginId,
      phone: fixture.user.phone,
    );
    container
        .read(apiClientProvider)
        .dio
        .interceptors
        .add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              methods.add(request.method);
              if (!started.isCompleted) started.complete();
              await hold?.future;
              if (timeout && request.method == 'PUT') {
                handler.reject(
                  DioException(
                    requestOptions: request,
                    type: DioExceptionType.receiveTimeout,
                  ),
                );
                return;
              }
              final code = rotate && methods.length == 1 ? 401 : status;
              if (code != null) {
                handler.reject(
                  DioException(
                    requestOptions: request,
                    type: DioExceptionType.badResponse,
                    response: Response<void>(
                      requestOptions: request,
                      statusCode: code,
                    ),
                  ),
                  true,
                );
                return;
              }
              handler.resolve(
                Response<Object?>(
                  requestOptions: request,
                  statusCode: 200,
                  data: {
                    'household_id': home,
                    'owner_name': 'Server Owner',
                    'shop_name': 'Server Shop',
                    'address': 'Server Road',
                    'business_phone': '0900000001',
                    'tax_code': null,
                    'sector_code': 'DIGITAL_CONTENT',
                    'household_setup_done': complete,
                    'onboarding_completed_at': complete
                        ? '2026-12-22T08:30:00.000Z'
                        : null,
                    'updated_at': '2026-12-22T08:30:00.000Z',
                  },
                ),
              );
            },
          ),
        );
  }

  Future<void> pump(
    WidgetTester tester, {
    BusinessSetupDraft draft = _draft,
    bool welcome = false,
  }) async {
    container.read(businessSetupDraftProvider.notifier).state = draft;
    final router = GoRouter(
      initialLocation: AppRoutes.onboardingDone,
      routes: [
        GoRoute(
          path: AppRoutes.onboardingDone,
          builder: (_, _) =>
              welcome ? const WelcomeScreen() : const SetupDoneScreen(),
        ),
        GoRoute(
          path: AppRoutes.home,
          builder: (_, _) => const Scaffold(body: Text('home')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> switchAccount() async {
    final next = _session(id: 'b');
    await _store.save(next);
    controller.activate(next);
    await Future<void>.value();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final button = find.byKey(SetupDoneScreen.ctaKey);

  test(
    'legacy pending restore makes only GET and retains server snapshot',
    () async {
      final h = _Harness();
      await h.init(initial: _session(done: true));
      const legacy = SecureShopProfileStore('a');
      const pending = ShopProfile(shopName: 'Legacy edit', pendingSync: true);
      await legacy.save(pending);
      final c = h.container;
      final sub = c.listen(restoreHouseholdProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(restoreHouseholdProvider.future);
      final store = c.read(shopProfileStoreProvider) as ScopedShopProfileStore;
      expect(await store.load(), pending);
      expect(await legacy.load(), pending);
      expect((await store.loadServerSnapshot())!.shopName, 'Server Shop');
      expect(h.methods, ['GET']);
    },
  );

  testWidgets('T09 PUT preserves pending edit and saves server snapshot', (
    tester,
  ) async {
    final h = _Harness();
    await h.init();
    await h.pump(tester);
    final store =
        h.container.read(shopProfileStoreProvider) as ScopedShopProfileStore;
    const pending = ShopProfile(
      shopName: 'My local edit',
      taxCode: '1234567890',
      pendingSync: true,
    );
    await store.save(pending);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(h.done, isTrue);
    expect(h.methods, ['PUT']);
    expect(await store.load(), pending);
    expect((await store.loadServerSnapshot())!.shopName, 'Server Shop');
  });

  test('T15 two sessions without household use independent RAM only', () async {
    AuthSession unscoped(String id) {
      final value = _session(id: id);
      return AuthSession(
        accessToken: value.accessToken,
        refreshToken: value.refreshToken,
        expiresAt: value.expiresAt,
        user: value.user,
        role: value.role,
      );
    }

    final h = _Harness();
    await h.init(initial: unscoped('a'));
    final c = h.container;
    const edit = ShopProfile(shopName: 'A only', pendingSync: true);
    final a = c.read(shopProfileStoreProvider);
    expect(a, isA<MemoryShopProfileStore>());
    await a.save(edit);
    await c.read(onboardingPrefsProvider).saveSetup(_draft.toSetupOrNull()!);
    await c.read(onboardingPrefsProvider).markDone();
    final b = unscoped('b');
    await h._store.save(b);
    h.controller.activate(b);
    expect(await c.read(shopProfileStoreProvider).load(), isNull);
    expect(await c.read(onboardingPrefsProvider).readSetup(), isNull);
    expect(await c.read(onboardingPrefsProvider).isDone(), isFalse);
    final again = unscoped('a');
    await h._store.save(again);
    h.controller.activate(again);
    expect(await c.read(shopProfileStoreProvider).load(), isNull);
    expect(await c.read(onboardingPrefsProvider).readSetup(), isNull);
    expect(h.methods, isEmpty);
  });

  for (final brokenSession in [false, true]) {
    test(
      brokenSession
          ? 'T22 session write fails closed'
          : 'T21 backend false before malformed cache',
      () async {
        final h = _Harness()..complete = false;
        await h.init(
          initial: _session(done: true).copyWith(householdConfirmed: true),
        );
        final c = h.container;
        final key = 'dt13_pos.${c.read(onboardingScopeProvider)}shop_profile';
        const native = FlutterSecureStorage();
        await native.write(key: key, value: '{invalid');
        h._store.rejectSave = brokenSession;
        final sub = c.listen(restoreHouseholdProvider, (_, _) {});
        addTearDown(sub.close);
        final result = c.read(restoreHouseholdProvider.future);
        if (brokenSession) {
          await expectLater(result, throwsA(isA<SessionStorageFailure>()));
        } else {
          await result;
        }
        final auth = c.read(authControllerProvider);
        expect(auth.requireValue.isSignedIn, isTrue);
        expect(auth.requireValue.householdSetupDone, isFalse);
        expect(authRedirect(auth, AppRoutes.home), AppRoutes.onboarding);
        expect(await native.read(key: key), '{invalid');
        expect((await h._store.read())!.user.householdSetupDone, brokenSession);
        expect(h.methods, ['GET']);
      },
    );
  }
  for (final local in [true, false]) {
    test(
      local ? 'T01 legacy true to server false' : 'T02 false to server true',
      () async {
        final h = _Harness()..complete = !local;
        await h.init(initial: _session(done: local));
        final c = h.container;
        final sub = c.listen(restoreHouseholdProvider, (_, _) {});
        await c.read(restoreHouseholdProvider.future);
        await c.pump();
        final session = (await h._store.read())!;
        expect(session.householdConfirmed, isTrue);
        expect(session.user.householdSetupDone, !local);
        expect(h.done, !local);
        expect(
          c.read(authControllerProvider).requireValue.checkingHousehold,
          isFalse,
        );
        expect(
          await c.read(onboardingPrefsProvider).readSetup(),
          local ? isNull : isNotNull,
        );
        expect(h.methods, ['GET']);
        sub.close();
      },
    );
  }

  for (final afterProfile in [false, true]) {
    test(
      afterProfile ? 'T04 restart after profile' : 'T03 restart before profile',
      () async {
        final h = _Harness();
        final shop = _Shop()..fail = !afterProfile;
        await h.init(shop: shop);
        h._store.rejectSave = afterProfile;
        final sub = h.container.listen(householdOnboardingProvider, (_, _) {});
        await expectLater(
          h.container
              .read(householdOnboardingProvider)!
              .submit(_draft.toSetupOrNull()!, active: () => true),
          throwsA(
            afterProfile ? isA<SessionStorageFailure>() : isA<Exception>(),
          ),
        );
        expect(h.methods, ['PUT']);
        expect(shop.current != null, afterProfile);
        expect(h.done, isFalse);
        sub.close();
        await h.container.pump();
        shop.fail = false;
        final next = _Harness();
        await next.init(
          initial: await h._store.read(),
          shop: shop,
          restart: true,
        );
        final restore = next.container.listen(
          restoreHouseholdProvider,
          (_, _) {},
        );
        await next.container.read(restoreHouseholdProvider.future);
        await next.container.pump();
        expect(next.methods, ['GET']);
        expect(next.done, isTrue);
        expect(shop.current!.shopName, 'Server Shop');
        expect((await next._store.read())!.householdConfirmed, isTrue);
        restore.close();
      },
    );
  }

  test('T17 ambiguous PUT and failed GET survive provider disposal', () async {
    final h = _Harness()
      ..timeout = true
      ..status = 503;
    await h.init();
    final c = h.container;
    final sub = c.listen(householdOnboardingProvider, (_, _) {});
    final previous = c.read(householdOnboardingProvider)!;
    await expectLater(
      previous.submit(_draft.toSetupOrNull()!, active: () => true),
      throwsA(HouseholdFailure.server),
    );
    sub.close();
    await c.pump();
    h.status = null;
    final next = c.listen(householdOnboardingProvider, (_, _) {});
    final operation = c.read(householdOnboardingProvider)!;
    expect(operation, isNot(same(previous)));
    await operation.submit(_draft.toSetupOrNull()!, active: () => true);
    expect(h.methods, ['PUT', 'GET', 'GET']);
    expect(h.done, isTrue);
    next.close();
  });

  for (final role in ['STAFF', 'ACCOUNTANT', 'ADMIN', 'OWNER']) {
    testWidgets(
      role == 'OWNER' ? 'T18 legacy deep link' : 'T16 waiting $role',
      (tester) async {
        final owner = role == 'OWNER';
        final h = _Harness()
          ..complete = false
          ..hold = Completer<void>();
        await h.init(
          initial: _session(role: role, done: owner),
        );
        final router = h.container.read(appRouterProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        for (final path in [AppRoutes.home, AppRoutes.onboardingDone]) {
          router.go(path);
          await tester.pumpAndSettle();
          expect(
            router.routeInformationProvider.value.uri.path,
            AppRoutes.onboarding,
          );
          expect(find.byType(SetupDoneScreen), findsNothing);
          expect(find.byKey(WelcomeScreen.ctaKey), findsNothing);
        }
        if (owner) {
          expect(h.methods, ['GET']);
          h.hold!.complete();
          await tester.pumpAndSettle();
          expect(find.byKey(WelcomeScreen.ctaKey), findsOneWidget);
          expect(h.done, isFalse);
          expect(h.methods, ['GET']);
        } else {
          expect(
            find.text('Vui lòng chờ chủ hộ hoàn tất thiết lập cửa hàng.'),
            findsOneWidget,
          );
          expect(find.text('Đăng xuất'), findsOneWidget);
          expect(h.methods, isEmpty);
          expect(h.done, isFalse);
        }
      },
    );
  }

  test('confirmed owner keeps offline access; legacy cannot bypass', () async {
    for (final confirmed in [true, false]) {
      final h = _Harness()..status = 503;
      await h.init(
        initial: _session(done: true).copyWith(householdConfirmed: confirmed),
      );
      final listener = h.container.listen(restoreHouseholdProvider, (_, _) {});
      addTearDown(listener.close);
      await expectLater(
        h.container.read(restoreHouseholdProvider.future),
        throwsA(HouseholdFailure.server),
      );
      final state = h.container.read(authControllerProvider).requireValue;
      expect(state.checkingHousehold, !confirmed);
      expect(state.householdSetupDone, isTrue);
      expect(h.methods, ['GET']);
    }
  });
  testWidgets('waits for one PUT, persists server profile, no pending edit', (
    tester,
  ) async {
    final h = _Harness()..hold = Completer<void>();
    await h.init();
    await h.pump(tester);
    await tester.tap(button);
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(h.methods, ['PUT']);
    expect(h.done, isFalse);
    expect(await h.container.read(onboardingPrefsProvider).isDone(), isFalse);
    h.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
    expect(h.done, isTrue);
    expect((await h._store.read())!.user.householdSetupDone, isTrue);
    final setup = await h.container.read(onboardingPrefsProvider).readSetup();
    expect(setup!.industry, Industry.digitalContent);
    expect(setup.phone, '0900000001');
    expect(
      await h.container.read(shopProfileProvider.future),
      const ShopProfile(
        shopName: 'Server Shop',
        ownerName: 'Server Owner',
        address: 'Server Road',
      ),
    );
    expect(h.methods, ['PUT']);
  });
  for (final code in [403, 404, 422]) {
    testWidgets('PUT $code stays on setup and retains draft', (tester) async {
      final h = _Harness()..status = code;
      await h.init();
      await h.pump(tester);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(h.done, isFalse);
      expect(h.methods, ['PUT']);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('home'), findsNothing);
      expect(h.container.read(businessSetupDraftProvider).shopName, 'Draft');
    });
  }
  for (final committed in [true, false]) {
    testWidgets('timeout reconciles once, committed=$committed', (
      tester,
    ) async {
      final h = _Harness()
        ..timeout = true
        ..complete = committed;
      await h.init();
      await h.pump(tester);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(h.methods, ['PUT', 'GET']);
      expect(h.done, committed);
      expect(find.text('home'), committed ? findsOneWidget : findsNothing);
    });
  }
  testWidgets('local failure retries by GET only', (tester) async {
    final shop = _Shop()..fail = true;
    final h = _Harness();
    await h.init(shop: shop);
    await h.pump(tester);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(h.done, isFalse);
    expect(find.text('home'), findsNothing);
    shop.fail = false;
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(h.methods, ['PUT', 'GET']);
    expect(h.done, isTrue);
    expect(shop.current!.pendingSync, isFalse);
  });
  testWidgets('rotation during PUT preserves rotated pair and login', (
    tester,
  ) async {
    final h = _Harness()..rotate = true;
    await h.init();
    final login = (await h._store.read())!.loginId;
    await h.pump(tester);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final session = (await h._store.read())!;
    expect(h.refreshes, 1);
    expect(session.loginId, login);
    expect(session.refreshToken, 'fake-refresh-2');
    expect(session.user.householdSetupDone, isTrue);
    expect(h.methods, ['PUT', 'PUT']);
  });
  for (final action in ['logout', 'switch', 'missing', 'dispose']) {
    testWidgets('discard PUT on $action', (tester) async {
      final h = _Harness()..hold = Completer<void>();
      await h.init();
      await h.pump(tester);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(h.started.isCompleted, isTrue);
      switch (action) {
        case 'logout':
          final logout = h.controller.logout();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 20));
          await logout;
        case 'switch':
          await h.switchAccount();
        case 'missing':
          await h._store.clear();
        case 'dispose':
          await tester.pumpWidget(const SizedBox());
      }
      h.hold!.complete();
      await tester.pumpAndSettle();
      expect(h.done, isFalse);
      expect(find.text('home'), findsNothing);
      expect((await h._store.read())?.user.householdSetupDone, isNot(true));
      expect(h.methods, ['PUT']);
    });
  }
  testWidgets('empty draft never fabricates a name', (tester) async {
    final h = _Harness();
    await h.init();
    await h.pump(tester, draft: const BusinessSetupDraft(shopName: '  '));
    expect(find.text('Quán của tôi'), findsNothing);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(h.methods, isEmpty);
    expect(h.done, isFalse);
  });
  testWidgets('real Auth hides skip and refuses local completion', (
    tester,
  ) async {
    final h = _Harness();
    await h.init();
    await h.pump(tester, welcome: true);
    expect(find.byKey(WelcomeScreen.skipKey), findsNothing);
    await expectLater(
      h.controller.completeHouseholdSetup(),
      throwsA(isA<SessionChanged>()),
    );
    expect(h.methods, ['GET']);
  });
  test('GET restores once and isolates legacy and second account', () async {
    final h = _Harness();
    await h.init(initial: _session(done: true));
    final c = h.container;
    final sub = c.listen(restoreHouseholdProvider, (_, _) {});
    await c.read(restoreHouseholdProvider.future);
    expect((await c.read(shopProfileProvider.future)).shopName, 'Server Shop');
    expect(await c.read(businessProfileNotifierProvider.future), isNull);
    expect(h.methods, ['GET']);
    await h.switchAccount();
    expect(c.read(shopProfileProvider).value?.shopName, isNot('Server Shop'));
    expect(await c.read(onboardingPrefsProvider).readSetup(), isNull);
    expect((await c.read(shopProfileProvider.future)).shopName, isEmpty);
    expect(h.methods, ['GET']);
    sub.close();
  });
  test('late GET cannot populate the next account', () async {
    final h = _Harness()..hold = Completer<void>();
    await h.init(initial: _session(done: true));
    final sub = h.container.listen(restoreHouseholdProvider, (_, _) {});
    await h.started.future.timeout(const Duration(seconds: 3));
    await h.switchAccount();
    h.hold!.complete();
    await h.container.pump();
    expect(await h.container.read(onboardingPrefsProvider).readSetup(), isNull);
    expect(h.done, isFalse);
    sub.close();
  });
  test('failed GET does not invalidate login or loop', () async {
    final h = _Harness()..status = 503;
    await h.init(initial: _session(done: true));
    final sub = h.container.listen(restoreHouseholdProvider, (_, _) {});
    await expectLater(
      h.container.read(restoreHouseholdProvider.future),
      throwsA(HouseholdFailure.server),
    );
    await h.container.pump();
    expect(h.done, isTrue);
    expect(h.methods, ['GET']);
    sub.close();
  });
  for (final role in ['STAFF', 'ADMIN', 'ACCOUNTANT']) {
    test('no owner GET for $role', () async {
      final h = _Harness();
      await h.init(initial: _session(done: true, role: role));
      await h.container.read(restoreHouseholdProvider.future);
      expect(h.methods, isEmpty);
    });
  }
}
