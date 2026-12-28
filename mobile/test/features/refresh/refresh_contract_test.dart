import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/dto/auth_dtos.dart';
import 'package:dt13_pos/features/auth/data/login_api.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/token_storage.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:dt13_pos/features/auth/domain/usecases/refresh_session.dart';
import 'package:dt13_pos/features/auth/domain/usecases/restore_session.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/domain/household.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/auth_fakes.dart';

class _Storage extends Mock implements FlutterSecureStorage {}

String _jwt(
  int version, {
  String sub = 'account',
  String home = 'home',
  String role = 'OWNER',
}) {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'sub': sub,
        'household_id': home,
        'role': role,
        'sid': 'session-$version',
      }),
    ),
  );
  return 'header.$payload.signature';
}

AuthSession _login({
  String account = 'account',
  String home = 'home',
  int version = 1,
}) => AuthSession(
  user: AuthUser(
    id: account,
    phone: '0900000000',
    fullName: 'Demo',
    householdSetupDone: true,
  ),
  householdId: home,
  role: 'OWNER',
  accessToken: _jwt(version, sub: account, home: home),
  refreshToken: 'refresh-$version',
  expiresAt: t0.add(const Duration(minutes: 10)),
);

class _Server implements HttpClientAdapter {
  final entered = Completer<void>();
  Completer<void>? release;
  int status = 200;
  DioExceptionType? failure;
  final bodies = <Object?>[];
  final attempts = <({String path, String? key, bool renewed})>[];
  final response = <String, Object?>{
    'access_token': _jwt(2),
    'refresh_token': 'refresh-2',
    'expires_in': 900,
    'household_id': 'home',
    'role': 'OWNER',
  };
  ResponseBody json(Object? value, int code) => ResponseBody.fromString(
    jsonEncode(value),
    code,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = await requestStream?.expand((b) => b).toList();
    final path = options.uri.path;
    if (path == '/api/v1/auth/refresh') {
      expect(options.method, 'POST');
      expect(options.headers.containsKey('Authorization'), isFalse);
      bodies.add(jsonDecode(utf8.decode(bytes!)));
      if (!entered.isCompleted) entered.complete();
      await release?.future;
      if (failure != null) {
        throw DioException(requestOptions: options, type: failure!);
      }
      return json(
        status == 200
            ? response
            : {
                'error': {
                  'code': status == 401
                      ? 'UNAUTHENTICATED'
                      : 'PROVIDER_UNAVAILABLE',
                },
              },
        status,
      );
    }
    final renewed = options.headers['Authorization'] == 'Bearer ${_jwt(2)}';
    attempts.add((
      path: path,
      key: options.headers['Idempotency-Key'] as String?,
      renewed: renewed,
    ));
    if (!renewed) {
      return json({
        'error': {'code': 'UNAUTHENTICATED'},
      }, 401);
    }
    return json({
      'household_id': 'home',
      'owner_name': 'Demo',
      'shop_name': 'Server',
      'address': null,
      'business_phone': null,
      'tax_code': null,
      'sector_code': 'SERVICE',
      'household_setup_done': true,
      'onboarding_completed_at': '2026-12-22T08:30:00.000Z',
      'updated_at': '2026-12-22T08:30:00.000Z',
    }, 200);
  }

  @override
  void close({bool force = false}) {}
}

// Pause only the handoff to production CAS, never its storage lock.
class _PendingGate implements AtomicSessionStore {
  final store = const AuthTokenStorage();
  final entered = Completer<void>();
  final resume = Completer<void>();
  @override
  Future<AuthSession?> read() => store.read();
  @override
  Future<void> clear() => store.clear();
  @override
  Future<void> save(AuthSession session) => store.save(session);
  @override
  Future<bool> replaceIfCurrent(
    AuthSession expected,
    AuthSession? replacement,
  ) async {
    if (replacement?.rotationPending == true) {
      entered.complete();
      await resume.future;
    }
    return store.replaceIfCurrent(expected, replacement);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const env = AppEnv(
    flavor: Flavor.dev,
    apiBaseUrl: 'https://example.invalid/api/v1',
    enableHttpLog: false,
  );
  const store = AuthTokenStorage();
  late ProviderContainer container;
  late AuthController controller;
  late Dio dio;
  late _Server server;
  late AuthSession original;
  late MemoryLocalPinStore localPins;
  _PendingGate? gate;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    gate = null;
    original = _login();
    localPins = MemoryLocalPinStore({
      original.user.phone: PinHasher.hash('495283'),
    });
    await store.save(original);
    server = _Server();
    final raw = Dio(BaseOptions(baseUrl: env.apiBaseUrl))
      ..httpClientAdapter = server;
    container = ProviderContainer(
      overrides: [
        localPinStoreProvider.overrideWithValue(localPins),
        appEnvProvider.overrideWithValue(env),
        sessionStoreProvider.overrideWithValue(store),
        refreshSessionProvider.overrideWith(
          (ref) =>
              RefreshSession(ref.watch(authRepositoryProvider), gate ?? store),
        ),
        clockProvider.overrideWithValue(FakeClock(t0)),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        authDioProvider.overrideWithValue(raw),
      ],
    );
    addTearDown(() {
      container.dispose();
      raw.close(force: true);
    });
    await container.read(authControllerProvider.future);
    controller = container.read(authControllerProvider.notifier);
    dio = container.read(apiClientProvider).dio..httpClientAdapter = server;
  });

  test('offline cold restore keeps account and requires the matching PIN gate', () async {
    await store.save(original.copyWith(
      expiresAt: t0.subtract(const Duration(minutes: 1)),
    ));
    server.failure = DioExceptionType.connectionError;
    container.invalidate(authControllerProvider);
    final restored = await container.read(authControllerProvider.future);
    expect(restored.offlineGrace, isTrue);
    expect(restored.user?.id, original.user.id);
    expect(restored.householdId, original.householdId);
    expect(restored.localPinVerified, isFalse);
    controller = container.read(authControllerProvider.notifier);
    controller.markLocalPinVerified(loginId: 'previous-login', phone: original.user.phone);
    expect(container.read(authControllerProvider).requireValue.localPinVerified, isFalse);
    expect((await store.read())?.rotationPending, isFalse);
  });

  test('cached real session without a local PIN requires online sign-in', () async {
    await localPins.clear(original.user.phone);
    container.invalidate(authControllerProvider);
    final restored = await container.read(authControllerProvider.future);
    expect(restored.isSignedIn, isFalse);
    expect((await store.read())?.loginId, original.loginId);
  });

  final profile = Household(
    householdId: 'home',
    ownerName: 'Demo',
    shopName: 'Server',
    address: null,
    businessPhone: null,
    taxCode: null,
    industry: Industry.service,
    onboardingCompletedAt: t0,
    householdSetupDone: true,
    updatedAt: t0,
  );
  for (final scenario in [
    'T05 snapshot before CAS',
    'T06 pending',
    'T07 late refresh',
  ]) {
    test(scenario, () async {
      final pendingGate = _PendingGate();
      if (scenario.startsWith('T05')) {
        gate = pendingGate;
        container.invalidate(refreshSessionProvider);
      }
      final initial = original.copyWith(
        user: original.user.copyWith(householdSetupDone: false),
      );
      await store.save(initial);
      controller.activate(initial);
      server.release = Completer<void>();
      final replay = dio.get<Object?>('/households/me');
      if (gate != null) {
        await pendingGate.entered.future;
      } else {
        await server.entered.future;
        expect((await store.read())!.rotationPending, isTrue);
      }
      await controller.completeHouseholdSetup(
        confirmed: profile,
        expectedLoginId: initial.loginId,
      );
      if (gate != null) {
        pendingGate.resume.complete();
        await server.entered.future;
      }
      final during = (await store.read())!;
      expect(during.rotationPending, isTrue);
      expect(during.user.householdSetupDone, isTrue);
      if (scenario.startsWith('T07')) {
        // A later backend decision must win over both earlier snapshots.
        await controller.reconcileHousehold(
          Household(
            householdId: 'home',
            ownerName: 'Demo',
            shopName: null,
            address: null,
            businessPhone: null,
            taxCode: null,
            industry: null,
            onboardingCompletedAt: null,
            householdSetupDone: false,
            updatedAt: t0,
          ),
          initial.loginId,
        );
      }
      server.release!.complete();
      await replay;
      expect(server.attempts.map((a) => a.renewed), [false, true]);
      expect(server.bodies.length, 1);
      final fresh = (await const AuthTokenStorage(
        storage: FlutterSecureStorage(),
      ).read())!;
      expect(fresh.accessToken, _jwt(2));
      expect(fresh.refreshToken, 'refresh-2');
      expect(fresh.loginId, original.loginId);
      expect(fresh.householdId, 'home');
      expect(fresh.role, 'OWNER');
      expect(fresh.user.id, 'account');
      expect(fresh.user.householdSetupDone, !scenario.startsWith('T07'));
      expect(fresh.householdConfirmed, isTrue);
      expect(fresh.rotationPending, isFalse);
      final state = container.read(authControllerProvider).requireValue;
      expect(state.user, fresh.user);
      expect(state.householdId, fresh.householdId);
      expect(state.loginId, fresh.loginId);
    });
  }
  test(
    'T12 deleted before atomic confirmation cannot resurrect session',
    () async {
      final snapshot = (await store.read())!;
      await store.clear();
      await expectLater(
        store.confirmHousehold(snapshot, true),
        throwsA(isA<SessionChanged>()),
      );
      expect(await store.read(), isNull);
    },
  );

  test(
    'wire JSON, no user, rotated pair persists without resetting PIN or profile',
    () async {
      controller.markLocalPinVerified(
        loginId: original.loginId,
        phone: original.user.phone,
      );
      expect(await controller.refreshTokens(), isTrue);
      expect(server.bodies, [
        {'refresh_token': 'refresh-1'},
      ]);
      final fresh = (await store.read())!;
      expect(fresh.accessToken, _jwt(2));
      expect(fresh.refreshToken, 'refresh-2');
      expect(fresh.loginId, original.loginId);
      expect(fresh.user, original.user);
      expect(fresh.householdId, 'home');
      expect(fresh.role, 'OWNER');
      expect(fresh.expiresAt, t0.add(const Duration(seconds: 900)));
      expect(
        container.read(authControllerProvider).value!.localPinVerified,
        isTrue,
      );
      server.response.addAll({
        'access_token': _jwt(3),
        'refresh_token': 'refresh-3',
      });
      await controller.refreshTokens();
      expect(server.bodies.last, {'refresh_token': 'refresh-2'});
    },
  );
  for (final key in [
    'access_token',
    'refresh_token',
    'household_id',
    'role',
    'expires_in',
  ]) {
    test('missing $key', () async {
      server.response.remove(key);
      await expectLater(
        controller.refreshTokens(),
        throwsA(isA<RotationUncertain>()),
      );
      expect((await store.read())!.rotationPending, isTrue);
    });
  }
  for (final value in <Object>[0, -1, 1.5, '900', true]) {
    test('invalid expires_in $value', () async {
      server.response['expires_in'] = value;
      await expectLater(
        controller.refreshTokens(),
        throwsA(isA<RotationUncertain>()),
      );
    });
  }
  for (final entry in <String, Map<String, Object>>{
    'household': {'household_id': 'other'},
    'role': {'role': 'ADMIN'},
    'JWT sub': {'access_token': _jwt(2, sub: 'other')},
    'JWT household': {'access_token': _jwt(2, home: 'other')},
    'JWT role': {'access_token': _jwt(2, role: 'STAFF')},
    'old refresh': {'refresh_token': 'refresh-1'},
    'old access': {'access_token': _jwt(1)},
  }.entries) {
    test('reject conflicting ${entry.key}', () async {
      server.response.addAll(entry.value);
      await expectLater(
        controller.refreshTokens(),
        throwsA(isA<SessionChanged>()),
      );
      expect((await store.read())!.accessToken, original.accessToken);
    });
  }
  test('login keeps household separate from account through storage', () async {
    final login = LoginVerificationResponse.fromJson({
      'access_token': original.accessToken,
      'refresh_token': original.refreshToken,
      'expires_in': 900,
      'role': 'OWNER',
      'household_id': 'home',
      'user': {
        'id': 'account',
        'phone': '0900000000',
        'full_name': 'Demo',
        'role': 'OWNER',
        'householdSetupDone': false,
      },
    }).toSession(t0);
    await store.save(login);
    final reopened = (await store.read())!;
    expect(reopened.user.id, 'account');
    expect(reopened.householdId, 'home');
    expect(reopened.role, 'OWNER');
    expect(reopened.loginId, isNot(original.loginId));
    controller.activate(reopened);
    await controller.refreshTokens();
    expect((await store.read())!.user.householdSetupDone, isFalse);
  });

  test('rejection clears only the rejected session', () async {
    server.status = 401;
    await expectLater(
      dio.get<Object?>('/resource'),
      throwsA(isA<DioException>()),
    );
    expect(await store.read(), isNull);
    expect(container.read(authControllerProvider).value!.isSignedIn, isFalse);
    expect(server.bodies.length, 1);
  });
  test('restore joins a rotation already in flight', () async {
    server.release = Completer<void>();
    final pending = controller.refreshTokens();
    await server.entered.future;
    final restore = container.read(restoreSessionProvider)();
    await Future<void>.delayed(Duration.zero);
    server.release!.complete();
    expect(await pending, isTrue);
    final result = await restore as RestoreSignedIn;
    expect(result.session.refreshToken, 'refresh-2');
    expect(result.offlineGrace, isFalse);
    expect(server.bodies.length, 1);
  });

  test('stale logout cannot clear a newer login already in storage', () async {
    final replacement = _login(version: 3);
    await store.save(replacement);
    await controller.logout();
    expect((await store.read())!.loginId, replacement.loginId);
  });

  test('offline retains login', () async {
    server.failure = DioExceptionType.connectionError;
    await expectLater(controller.refreshTokens(), throwsA(isA<Offline>()));
    expect(container.read(authControllerProvider).value!.isSignedIn, isTrue);
    expect((await store.read())!.loginId, original.loginId);
  });
  for (final status in [500, 503]) {
    test('server $status is not a rejected credential', () async {
      server.status = status;
      await expectLater(
        controller.refreshTokens(),
        throwsA(isA<RefreshServerFailure>()),
      );
      expect((await store.read())!.loginId, original.loginId);
    });
  }
  for (final type in [
    DioExceptionType.connectionTimeout,
    DioExceptionType.sendTimeout,
    DioExceptionType.receiveTimeout,
  ]) {
    test('no automatic reuse after $type, including restoration', () async {
      await store.save(original.copyWith(expiresAt: t0));
      server.failure = type;
      await expectLater(
        controller.refreshTokens(),
        throwsA(isA<RotationUncertain>()),
      );
      await expectLater(
        controller.refreshTokens(),
        throwsA(isA<RotationUncertain>()),
      );
      final restored =
          await container.read(restoreSessionProvider)() as RestoreSignedIn;
      expect(restored.offlineGrace, isTrue);
      expect(server.bodies.length, 1);
    });
  }
  test(
    'parallel 401s share one rotation and only replay with new access',
    () async {
      await Future.wait([
        for (var i = 0; i < 4; i++) dio.get<Object?>('/item/$i'),
      ]);
      expect(server.bodies.length, 1);
      expect(server.attempts.where((a) => a.renewed).length, 4);
      expect(server.attempts.length, 8);
    },
  );
  test('refresh endpoint cannot recursively refresh', () async {
    server.status = 401;
    await expectLater(
      dio.post<Object?>('/auth/refresh', data: {'refresh_token': 'demo'}),
      throwsA(isA<DioException>()),
    );
    expect(server.bodies.length, 1);
  });
  test('no automatic replay of unkeyed writes or multipart', () async {
    await expectLater(
      dio.post<Object?>('/write', data: {'v': 1}),
      throwsA(isA<DioException>()),
    );
    await expectLater(
      dio.post<Object?>(
        '/upload',
        data: FormData.fromMap({'a': 'b'}),
        options: Options(headers: {'Idempotency-Key': 'key'}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(server.bodies, isEmpty);
    expect(server.attempts.length, 2);
  });
  test('keyed write preserves key across replay', () async {
    await dio.post<Object?>(
      '/write',
      data: {'v': 1},
      options: Options(headers: {'Idempotency-Key': 'key'}),
    );
    expect(server.attempts.map((a) => a.key), ['key', 'key']);
  });
  for (final mode in [
    'logout',
    'other account',
    'same account',
    'stale rejection',
  ]) {
    test('discard delayed refresh after $mode', () async {
      server.release = Completer<void>();
      final pending = expectLater(
        dio.get<Object?>('/resource'),
        throwsA(isA<DioException>()),
      );
      await server.entered.future;
      AuthSession? replacement;
      if (mode == 'logout') {
        await controller.logout();
      } else {
        replacement = mode == 'other account'
            ? _login(version: 3, account: 'other', home: 'two')
            : _login(version: 3);
        await store.save(replacement);
        controller.activate(replacement);
      }
      if (mode == 'stale rejection') server.status = 401;
      server.release!.complete();
      await pending;
      expect((await store.read())?.loginId, replacement?.loginId);
      expect(
        container.read(authControllerProvider).value!.loginId,
        replacement?.loginId,
      );
      expect(server.attempts.length, mode == 'logout' ? 2 : 1);
    });
  }
  for (final put in [false, true]) {
    test(
      'Household ${put ? 'PUT' : 'GET'} through real refresh stack',
      () async {
        final sub = container.listen(householdRepositoryProvider, (_, _) {});
        final repository = sub.read()!;
        final household = put
            ? await repository.completeOnboarding(
                const BusinessSetup(
                  shopName: 'Draft',
                  phone: '',
                  industry: Industry.service,
                ),
              )
            : await repository.readCurrent();
        expect(household.shopName, 'Server');
        expect(server.bodies.length, 1);
        expect(server.attempts.map((a) => a.renewed), [false, true]);
        sub.close();
      },
    );
  }
  test('legacy four keys upgraded without deleting unrelated data', () async {
    FlutterSecureStorage.setMockInitialValues({
      AuthTokenStorage.accessTokenKey: original.accessToken,
      AuthTokenStorage.refreshTokenKey: original.refreshToken,
      AuthTokenStorage.expiresAtKey: original.expiresAt.toIso8601String(),
      AuthTokenStorage.userKey: jsonEncode(
        UserDto.fromDomain(original.user).toJson(),
      ),
      'other': 'keep',
    });
    final restored =
        await container.read(restoreSessionProvider)() as RestoreSignedIn;
    expect(restored.session.householdId, 'home');
    expect(restored.session.user.id, 'account');
    expect((await store.read())!.loginId, restored.session.loginId);
    expect(await const FlutterSecureStorage().read(key: 'other'), 'keep');
  });
  test('secure storage commit failure cannot expose a partial pair', () async {
    final native = _Storage();
    var raw = await const FlutterSecureStorage().read(
      key: AuthTokenStorage.userKey,
    );
    when(
      () => native.read(key: AuthTokenStorage.userKey),
    ).thenAnswer((_) async => raw);
    var writes = 0;
    when(
      () => native.write(
        key: AuthTokenStorage.userKey,
        value: any(named: 'value'),
      ),
    ).thenAnswer((call) async {
      if (++writes == 2) throw Exception('write failed');
      raw = call.namedArguments[#value] as String;
    });
    final broken = AuthTokenStorage(storage: native);
    final refresh = RefreshSession(
      container.read(authRepositoryProvider),
      broken,
    );
    await expectLater(refresh(), throwsA(isA<SessionStorageFailure>()));
    final pending = (await broken.read())!;
    expect(pending.rotationPending, isTrue);
    expect(pending.accessToken, original.accessToken);
    expect(pending.refreshToken, original.refreshToken);
    await expectLater(refresh(), throwsA(isA<RotationUncertain>()));
    expect(server.bodies.length, 1);
  });
}
