import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/network/api_client.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/network/token_storage.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:dt13_pos/features/onboarding/data/household_dto.dart';
import 'package:dt13_pos/features/onboarding/data/household_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_repository.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/domain/household.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const draft = BusinessSetup(
  shopName: ' Draft ',
  address: ' Road ',
  phone: ' 0900000000 ',
  industry: Industry.service,
);
const stamp = '2026-12-22T08:30:00.000Z';
const profile = <String, Object?>{
  'household_id': 'home',
  'owner_name': 'Demo Owner',
  'shop_name': 'Server',
  'address': null,
  'business_phone': null,
  'tax_code': null,
  'sector_code': 'SERVICE',
  'household_setup_done': true,
  'onboarding_completed_at': stamp,
  'updated_at': stamp,
};
final incomplete = {
  ...profile,
  'shop_name': null,
  'sector_code': null,
  'household_setup_done': false,
  'onboarding_completed_at': null,
};

String jwt([String sub = 'account', String home = 'home', int version = 1]) {
  final payload = base64Url.encode(
    utf8.encode(jsonEncode({'sub': sub, 'household_id': home, 'v': version})),
  );
  return 'test.$payload.signature';
}

class _Auth extends AuthController {
  @override
  Future<AuthState> build() async => signedIn('account');
  AuthState signedIn(String id) => AuthState(
    user: AuthUser(
      id: id,
      phone: '0900000000',
      fullName: 'Demo',
      householdSetupDone: false,
    ),
  );
  void change(String? id) => state = AsyncData(
    id == null ? const AuthState.signedOut() : signedIn(id),
  );
}

class _Server implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  final started = Completer<void>();
  Completer<void>? hold;
  Object? data = profile;
  int status = 200;
  DioExceptionType? failure;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    if (!started.isCompleted) started.complete();
    await hold?.future;
    final error = failure;
    if (error != null) throw DioException(requestOptions: options, type: error);
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late InMemoryTokenStorage tokens;
  late ProviderContainer container;
  late _Auth auth;
  late HouseholdRepository repo;
  late ProviderSubscription<HouseholdRepository?> subscription;
  late ApiClient client;
  var refreshes = 0;
  Future<bool> Function()? refresh;

  setUp(() async {
    const env = AppEnv(
      flavor: Flavor.dev,
      apiBaseUrl: 'https://example.invalid/api/v1',
      enableHttpLog: false,
    );
    tokens = InMemoryTokenStorage();
    await tokens.saveAccessToken(jwt());
    server = _Server();
    auth = _Auth();
    refreshes = 0;
    refresh = null;
    client = ApiClient(
      env: env,
      tokenStorage: tokens,
      refresher: () async {
        refreshes++;
        return await refresh?.call() ?? false;
      },
    );
    client.dio.httpClientAdapter = server;
    container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(env),
        apiClientProvider.overrideWithValue(client),
        tokenStorageProvider.overrideWithValue(tokens),
        authControllerProvider.overrideWith(() => auth),
      ],
    );
    addTearDown(() {
      container.dispose();
      client.dio.close(force: true);
    });
    await container.read(authControllerProvider.future);
    subscription = container.listen(householdRepositoryProvider, (_, _) {});
    repo = subscription.read()!;
  });

  test(
    'GET incomplete, no implicit upload or inference from shop name',
    () async {
      server.data = {...incomplete, 'shop_name': 'Existing'};
      final value = await repo.readCurrent();
      expect(value.householdSetupDone, isFalse);
      expect(value.toBusinessSetup(), isNull);
      expect(server.calls.single.method, 'GET');
      expect(server.calls.single.uri.path, '/api/v1/households/me');
      expect(server.calls.single.headers['Authorization'], 'Bearer ${jwt()}');
    },
  );
  test('GET complete with nullable fields', () async {
    final value = await repo.readCurrent();
    expect(value.householdSetupDone, isTrue);
    expect(value.toBusinessSetup()!.phone, '');
    expect(value.taxCode, isNull);
    expect(value.updatedAt, DateTime.parse(stamp));
  });
  for (final industry in Industry.values) {
    test('PUT whitelist and server mapping ${industry.code}', () async {
      server.data = {...profile, 'sector_code': industry.code};
      final result = await repo.completeOnboarding(
        draft.copyWith(industry: industry),
      );
      final request = server.calls.single;
      expect(request.method, 'PUT');
      expect(request.uri.path, '/api/v1/households/me/onboarding');
      expect(request.data, {
        'shop_name': 'Draft',
        'address': 'Road',
        'business_phone': '0900000000',
        'sector_code': industry.code,
      });
      expect(result.toBusinessSetup()!.industry, industry);
    });
  }
  test(
    'blank optional fields become null; retry returns persisted profile',
    () async {
      const blank = BusinessSetup(
        shopName: 'Draft',
        phone: ' ',
        address: ' ',
        industry: Industry.service,
      );
      await repo.completeOnboarding(blank);
      final result = await repo.completeOnboarding(draft);
      expect(server.calls.first.data, {
        'shop_name': 'Draft',
        'business_phone': null,
        'address': null,
        'sector_code': 'SERVICE',
      });
      expect(result.toBusinessSetup()!.shopName, 'Server');
      expect(result.address, isNull);
      expect(result.onboardingCompletedAt, DateTime.parse(stamp));
    },
  );
  for (final key in profile.keys) {
    test('missing required key $key', () {
      expect(
        () => parseHousehold({...profile}..remove(key), 'home'),
        throwsA(HouseholdFailure.missingField),
      );
    });
  }
  for (final entry in <String, Object?>{
    'household_setup_done': 1,
    'address': 42,
    'business_phone': '123',
    'sector_code': 'UNKNOWN',
    'tax_code': 'abc',
    'updated_at': '2026-02-31T00:00:00.000Z',
    'onboarding_completed_at': null,
    'shop_name': null,
  }.entries) {
    test('invalid ${entry.key}', () async {
      server.data = {...profile, entry.key: entry.value};
      await expectLater(
        repo.readCurrent(),
        throwsA(
          entry.value is int
              ? HouseholdFailure.wrongType
              : HouseholdFailure.malformed,
        ),
      );
    });
  }
  test('non-object response', () async {
    server.data = [profile];
    await expectLater(repo.readCurrent(), throwsA(HouseholdFailure.malformed));
  });
  test('PUT cannot accept incomplete response', () async {
    server.data = incomplete;
    await expectLater(
      repo.completeOnboarding(draft),
      throwsA(HouseholdFailure.malformed),
    );
  });
  test('account id is not household id', () async {
    server.data = {...profile, 'household_id': 'account'};
    await expectLater(
      repo.readCurrent(),
      throwsA(HouseholdFailure.sessionMismatch),
    );
  });
  for (final e in {
    401: HouseholdFailure.unauthenticated,
    403: HouseholdFailure.forbidden,
    404: HouseholdFailure.notFound,
    422: HouseholdFailure.validation,
    500: HouseholdFailure.server,
    503: HouseholdFailure.server,
  }.entries) {
    test('HTTP ${e.key}', () async {
      server.status = e.key;
      await expectLater(repo.readCurrent(), throwsA(e.value));
      expect(refreshes, e.key == 401 ? 1 : 0);
    });
  }
  test('offline', () async {
    server.failure = DioExceptionType.connectionError;
    await expectLater(repo.readCurrent(), throwsA(HouseholdFailure.offline));
  });
  test('PUT timeout: reconcile via GET only', () async {
    server.failure = DioExceptionType.receiveTimeout;
    await expectLater(
      repo.completeOnboarding(draft),
      throwsA(HouseholdFailure.timeout),
    );
    expect(HouseholdFailure.timeout.reconcileAfterPut, isTrue);
    server.failure = null;
    expect((await repo.readCurrent()).shopName, 'Server');
    expect(server.calls.map((r) => r.method), ['PUT', 'GET']);
    expect(
      container.read(authControllerProvider).value!.householdSetupDone,
      isFalse,
    );
  });
  test('401 refresh and replay once', () async {
    server.status = 401;
    refresh = () async {
      await tokens.saveAccessToken(jwt('account', 'home', 2));
      server.status = 200;
      return true;
    };
    await repo.completeOnboarding(draft);
    expect(refreshes, 1);
    expect(server.calls.length, 2);
    expect(
      server.calls.last.headers['Authorization'],
      'Bearer ${jwt('account', 'home', 2)}',
    );
  });
  test('second 401 stops', () async {
    server.status = 401;
    refresh = () async {
      await tokens.saveAccessToken(jwt('account', 'home', 2));
      return true;
    };
    await expectLater(
      repo.readCurrent(),
      throwsA(HouseholdFailure.unauthenticated),
    );
    expect(refreshes, 1);
    expect(server.calls.length, 2);
  });
  test('never replay draft with another household bearer', () async {
    server.status = 401;
    refresh = () async {
      await tokens.saveAccessToken(jwt('account', 'other'));
      return true;
    };
    await expectLater(
      repo.completeOnboarding(draft),
      throwsA(HouseholdFailure.sessionMismatch),
    );
    expect(server.calls.length, 1);
  });
  test('reject wrong account before sending', () async {
    await tokens.saveAccessToken(jwt('other'));
    await expectLater(
      repo.completeOnboarding(draft),
      throwsA(HouseholdFailure.sessionMismatch),
    );
    expect(server.calls, isEmpty);
  });
  test('duplicate submission rejected while pending', () async {
    server.hold = Completer<void>();
    final pending = repo.completeOnboarding(draft);
    await server.started.future;
    await expectLater(
      repo.completeOnboarding(draft),
      throwsA(HouseholdFailure.busy),
    );
    server.hold!.complete();
    await pending;
    expect(server.calls.length, 1);
  });
  for (final action in ['logout', 'switch', 'dispose']) {
    test('discard delayed result on $action', () async {
      server.hold = Completer<void>();
      final pending = expectLater(
        repo.readCurrent(),
        throwsA(HouseholdFailure.cancelled),
      );
      await server.started.future;
      if (action == 'dispose') {
        subscription.close();
      } else {
        auth.change(action == 'switch' ? 'second' : null);
      }
      await container.pump();
      server.hold!.complete();
      await pending;
      if (action == 'switch') {
        await tokens.saveAccessToken(jwt('second', 'two'));
        server.data = {...profile, 'household_id': 'two'};
        expect((await subscription.read()!.readCurrent()).householdId, 'two');
      } else if (action == 'logout') {
        expect(subscription.read(), isNull);
      }
    });
  }
  test('fake auth bypasses remote repository', () {
    final fake = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(
          const AppEnv(
            flavor: Flavor.dev,
            apiBaseUrl: '',
            enableFakeAuth: true,
            enableHttpLog: false,
          ),
        ),
      ],
    );
    addTearDown(fake.dispose);
    expect(fake.read(householdRepositoryProvider), isNull);
  });
}
