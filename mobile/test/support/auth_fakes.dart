import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_user.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

/// Đồng hồ chỉnh tay.
final class FakeClock implements Clock {
  FakeClock(this.now);

  DateTime now;

  @override
  DateTime nowUtc() => now;
}

final DateTime t0 = DateTime.utc(2026, 12, 13, 1);

AuthUser user({bool setupDone = true}) => AuthUser(
  id: 'u1',
  phone: '0901234567',
  fullName: 'Chị Lan',
  householdSetupDone: setupDone,
);

AuthSession session({
  DateTime? expiresAt,
  bool setupDone = true,
  String access = 'access-1',
  String refresh = 'refresh-1',
}) => AuthSession(
  accessToken: access,
  refreshToken: refresh,
  expiresAt: expiresAt ?? t0.add(const Duration(hours: 1)),
  user: user(setupDone: setupDone),
);

/// Kho phiên trong RAM, đếm số lần gọi để assert.
class MemorySessionStore implements SessionStore {
  MemorySessionStore([this.current]);

  AuthSession? current;
  int saves = 0;
  int clears = 0;

  @override
  Future<AuthSession?> read() async => current;

  @override
  Future<void> save(AuthSession session) async {
    saves++;
    current = session;
  }

  @override
  Future<void> clear() async {
    clears++;
    current = null;
  }
}

/// Override đủ để AuthController chạy trong test mà không chạm plugin native
/// hay mạng: đồng hồ cố định, không chờ Splash, kho phiên RAM, repo giả,
/// kho PIN RAM (không PIN lưu → restore không ép qua /pin/gate).
List<Override> authTestOverrides({
  SessionStore? store,
  bool withClock = true,
  MemoryLocalPinStore? localPins,
  MemoryPinGateStore? gateStore,
}) => [
  if (withClock) clockProvider.overrideWithValue(FakeClock(t0)),
  splashMinDurationProvider.overrideWithValue(Duration.zero),
  sessionStoreProvider.overrideWithValue(
    store ?? MemorySessionStore(session(setupDone: false)),
  ),
  authRepositoryProvider.overrideWithValue(FakeAuthRepository(() => t0)),
  localPinStoreProvider.overrideWithValue(localPins ?? MemoryLocalPinStore()),
  pinGateStoreProvider.overrideWithValue(gateStore ?? MemoryPinGateStore()),
];
