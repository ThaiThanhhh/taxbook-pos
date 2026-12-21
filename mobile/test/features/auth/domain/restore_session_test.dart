import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/usecases/restore_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/auth_fakes.dart';

class _MockRepo extends Mock implements AuthRepository {}

void main() {
  late _MockRepo repo;
  late MemorySessionStore store;
  late RestoreSession restore;

  setUpAll(() => registerFallbackValue(session()));

  RestoreSession build() => RestoreSession(repo, store, () => t0);

  setUp(() {
    repo = _MockRepo();
    store = MemorySessionStore();
    restore = build();
  });

  test('1. không có token → đăng xuất, không gọi mạng', () async {
    final result = await restore();

    expect(result, isA<RestoreSignedOut>());
    verifyNever(() => repo.refresh(any()));
  });

  test('1b. refresh token rỗng cũng coi như chưa đăng nhập', () async {
    store.current = session(refresh: '');

    expect(await restore(), isA<RestoreSignedOut>());
  });

  test('2. token còn hạn → dùng user trong cache, không gọi mạng', () async {
    final cached = session(expiresAt: t0.add(const Duration(minutes: 10)));
    store.current = cached;

    final result = await restore();

    expect(result, isA<RestoreSignedIn>());
    final signedIn = result as RestoreSignedIn;
    expect(signedIn.session.user, cached.user);
    expect(signedIn.offlineGrace, isFalse);
    verifyNever(() => repo.refresh(any()));
  });

  test('2b. token sắp hết trong 30 giây → làm mới luôn', () async {
    store.current = session(expiresAt: t0.add(const Duration(seconds: 10)));
    final fresh = session(access: 'access-2');
    when(() => repo.refresh(any())).thenAnswer((_) async => fresh);

    await restore();

    verify(() => repo.refresh(any())).called(1);
  });

  test('3. hết hạn + refresh OK → lưu token mới', () async {
    store.current = session(expiresAt: t0.subtract(const Duration(hours: 1)));
    final fresh = session(access: 'access-2', refresh: 'refresh-2');
    when(() => repo.refresh(any())).thenAnswer((_) async => fresh);

    final result = await restore() as RestoreSignedIn;

    expect(result.session.accessToken, 'access-2');
    expect(result.offlineGrace, isFalse);
    expect(store.current?.refreshToken, 'refresh-2');
    expect(store.saves, 1);
  });

  test('4. hết hạn + refresh 401 → xóa phiên, về đăng nhập', () async {
    store.current = session(expiresAt: t0.subtract(const Duration(hours: 1)));
    when(() => repo.refresh(any())).thenThrow(const SessionExpired());

    final result = await restore();

    expect(result, isA<RestoreSignedOut>());
    expect(store.current, isNull);
    expect(store.clears, 1);
  });

  test('5. hết hạn + mất mạng → vào offline, giữ phiên', () async {
    final old = session(expiresAt: t0.subtract(const Duration(hours: 1)));
    store.current = old;
    when(() => repo.refresh(any())).thenThrow(const Offline());

    final result = await restore() as RestoreSignedIn;

    expect(result.offlineGrace, isTrue);
    expect(result.session.user, old.user);
    expect(
      store.current,
      isNotNull,
      reason: 'không xóa phiên khi chỉ mất mạng',
    );
    expect(store.clears, 0);
  });

  test(
    '5b. máy chủ lỗi lạ khi refresh → cũng vào offline, không đá ra',
    () async {
      store.current = session(expiresAt: t0.subtract(const Duration(hours: 1)));
      when(() => repo.refresh(any())).thenThrow(const Unknown());

      final result = await restore() as RestoreSignedIn;

      expect(result.offlineGrace, isTrue);
      expect(store.clears, 0);
    },
  );
}
