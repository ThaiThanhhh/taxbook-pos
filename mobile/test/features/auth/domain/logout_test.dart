import 'dart:async';

import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:dt13_pos/features/auth/domain/usecases/logout.dart';
import 'package:dt13_pos/features/auth/domain/usecases/refresh_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/auth_fakes.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

final class _BrokenStore implements SessionStore {
  _BrokenStore(this.current);

  AuthSession? current;

  @override
  Future<AuthSession?> read() async => current;

  @override
  Future<void> save(AuthSession value) async => current = value;

  @override
  Future<void> clear() async => throw const SessionStorageFailure();
}

void main() {
  late _MockAuthRepository repository;
  late MemorySessionStore store;

  setUpAll(() => registerFallbackValue(session()));

  setUp(() {
    repository = _MockAuthRepository();
    store = MemorySessionStore(session());
    when(() => repository.logout(any())).thenAnswer((_) async {});
  });

  test(
    'normal logout clears storage then sends the current refresh credential',
    () async {
      final events = <String>[];
      when(() => repository.logout(any())).thenAnswer((_) async {
        events.add('server');
      });

      await Logout(repository, store)();

      expect(store.current, isNull);
      expect(events, ['server']);
      verify(() => repository.logout('refresh-1')).called(1);
      verifyNever(() => repository.refresh(any()));
    },
  );

  test('rotationPending still logs out with the old credential', () async {
    final pending = session().copyWith(rotationPending: true);
    store.current = pending;
    when(() => repository.logout(any())).thenAnswer((_) async {});

    await Logout(repository, store)();

    expect(store.current, isNull);
    verify(() => repository.logout(pending.refreshToken)).called(1);
  });

  test('late refresh response cannot restore a session after logout', () async {
    final entered = Completer<void>();
    final release = Completer<AuthSession>();
    when(() => repository.refresh(any())).thenAnswer((_) async {
      entered.complete();
      return release.future;
    });
    when(() => repository.logout(any())).thenAnswer((_) async {});

    final refreshing = RefreshSession(repository, store)();
    await entered.future;
    await Logout(repository, store)();
    release.complete(session(access: 'access-2', refresh: 'refresh-2'));

    await expectLater(refreshing, throwsA(isA<SessionChanged>()));
    expect(store.current, isNull);
    verify(() => repository.logout('refresh-1')).called(1);
  });

  test(
    'a new login generation is preserved when an old logout finishes late',
    () async {
      final replacement = session(access: 'access-2', refresh: 'refresh-2');
      final entered = Completer<void>();
      final release = Completer<void>();
      when(() => repository.logout(any())).thenAnswer((_) async {
        entered.complete();
        await release.future;
      });

      final pendingLogout = Logout(repository, store)();
      await entered.future;
      await store.save(replacement);
      release.complete();
      await pendingLogout;

      expect((await store.read())!.loginId, replacement.loginId);
      verify(() => repository.logout('refresh-1')).called(1);
    },
  );

  test(
    'deleted session and login-id mismatch do not call the server',
    () async {
      store.current = null;
      await Logout(repository, store)(loginId: 'old-login');
      store.current = session();
      await Logout(repository, store)(loginId: 'other-login');

      verifyNever(() => repository.logout(any()));
    },
  );

  for (final failure in <AuthFailure>[
    const Offline(),
    const SessionExpired(),
    const RefreshServerFailure(),
  ]) {
    test(
      'local logout succeeds when server returns ${failure.runtimeType}',
      () async {
        when(() => repository.logout(any())).thenThrow(failure);

        await Logout(repository, store)();

        expect(store.current, isNull);
        verify(() => repository.logout('refresh-1')).called(1);
      },
    );
  }

  test(
    'secure-storage failure is not converted into a server logout',
    () async {
      final broken = _BrokenStore(session());

      await expectLater(
        Logout(repository, broken)(),
        throwsA(isA<SessionStorageFailure>()),
      );
      verifyNever(() => repository.logout(any()));
      expect(broken.current, isNotNull);
    },
  );

  test('double logout is locally idempotent', () async {
    when(() => repository.logout(any())).thenAnswer((_) async {});

    await Logout(repository, store)();
    await Logout(repository, store)();

    expect(store.current, isNull);
    verify(() => repository.logout('refresh-1')).called(1);
  });

  test('Fake Auth keeps local logout semantics', () async {
    final fake = FakeAuthRepository(() => t0)
      ..seedRegistered(FakeAuthRepository.demoPhone);
    final fakeStore = MemorySessionStore(session());

    await Logout(fake, fakeStore)();

    expect(fakeStore.current, isNull);
  });
}
