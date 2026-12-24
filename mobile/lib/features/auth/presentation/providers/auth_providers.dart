import 'dart:async';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/constants/app_constants.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/auth_api.dart';
import 'package:dt13_pos/features/auth/data/auth_repository_impl.dart';
import 'package:dt13_pos/features/auth/data/fake_account_store.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/data/secure_otp_guard_store.dart';
import 'package:dt13_pos/features/auth/data/token_storage.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/otp_guard_store.dart';
import 'package:dt13_pos/features/auth/domain/repositories/session_store.dart';
import 'package:dt13_pos/features/auth/domain/usecases/change_phone.dart';
import 'package:dt13_pos/features/auth/domain/usecases/change_pin.dart';
import 'package:dt13_pos/features/auth/domain/usecases/logout.dart';
import 'package:dt13_pos/features/auth/domain/usecases/refresh_session.dart';
import 'package:dt13_pos/features/auth/domain/usecases/register.dart';
import 'package:dt13_pos/features/auth/domain/usecases/request_otp.dart';
import 'package:dt13_pos/features/auth/domain/usecases/reset_pin.dart';
import 'package:dt13_pos/features/auth/domain/usecases/restore_session.dart';
import 'package:dt13_pos/features/auth/domain/usecases/verify_otp.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Phiên lưu trong kho khóa hệ điều hành. Test override bằng bản RAM.
final sessionStoreProvider = Provider<SessionStore>(
  (ref) =>
      AuthTokenStorage(allowFakeAuth: ref.watch(appEnvProvider).useFakeAuth),
  name: 'sessionStore',
);

/// Số lần nhập sai và giờ hết khóa, lưu trong kho khóa hệ điều hành để kill
/// app cũng không xóa được. Test override bằng bản RAM.
final otpGuardStoreProvider = Provider<OtpGuardStore>(
  (_) => const SecureOtpGuardStore(),
  name: 'otpGuardStore',
);

/// PIN thiết bị đã băm. Test override bằng [MemoryLocalPinStore].
final localPinStoreProvider = Provider<LocalPinStore>(
  (_) => const SecureLocalPinStore(),
  name: 'localPinStore',
);

/// Đếm lần sai PIN thiết bị + mốc khóa. Test override bằng [MemoryPinGateStore].
final pinGateStoreProvider = Provider<PinGateStore>(
  (_) => const SecurePinGateStore(),
  name: 'pinGateStore',
);

/// Dio trần cho `/auth/*`: KHÔNG gắn AuthInterceptor, để refresh không tự
/// kích hoạt refresh nữa (vòng lặp).
final authDioProvider = Provider<Dio>((ref) {
  final env = ref.watch(appEnvProvider);
  final dio = Dio(
    BaseOptions(
      baseUrl: env.apiBaseUrl,
      connectTimeout: AppConstants.connectTimeout,
      receiveTimeout: AppConstants.receiveTimeout,
      sendTimeout: AppConstants.sendTimeout,
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
    ),
  );
  ref.onDispose(dio.close);
  return dio;
}, name: 'authDio');

/// `ENABLE_FAKE_AUTH` (chỉ flavor dev) → bản giả; còn lại → máy chủ thật.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final clock = ref.watch(clockProvider);
  if (ref.watch(appEnvProvider).useFakeAuth) {
    // Tài khoản giả được lưu xuống máy (Keystore) nên tắt/mở lại app vẫn nhớ
    // số đã đăng ký. Luôn có sẵn 1 tài khoản demo để thử đăng nhập → trang chủ.
    return FakeAuthRepository(
      clock.nowUtc,
      store: const SecureFakeAccountStore(),
    )..seedRegistered(FakeAuthRepository.demoPhone, setupDone: true);
  }
  return AuthRepositoryImpl(AuthApi(ref.watch(authDioProvider)), clock.nowUtc);
}, name: 'authRepository');

/// Thời gian Splash tối thiểu. Test đặt `Duration.zero`.
final splashMinDurationProvider = Provider<Duration>(
  (_) => AppConstants.splashMinDuration,
  name: 'splashMinDuration',
);

final requestOtpProvider = Provider<RequestOtp>(
  (ref) => RequestOtp(ref.watch(authRepositoryProvider)),
);

final verifyOtpProvider = Provider<VerifyOtp>(
  (ref) => VerifyOtp(
    ref.watch(authRepositoryProvider),
    ref.watch(sessionStoreProvider),
  ),
);

final registerProvider = Provider<Register>(
  (ref) => Register(
    ref.watch(authRepositoryProvider),
    ref.watch(sessionStoreProvider),
  ),
);

final restoreSessionProvider = Provider<RestoreSession>(
  (ref) => RestoreSession(
    ref.watch(authRepositoryProvider),
    ref.watch(sessionStoreProvider),
    ref.watch(clockProvider).nowUtc,
  ),
);

final refreshSessionProvider = Provider<RefreshSession>(
  (ref) => RefreshSession(
    ref.watch(authRepositoryProvider),
    ref.watch(sessionStoreProvider),
  ),
);

final logoutProvider = Provider<Logout>(
  (ref) => Logout(
    ref.watch(authRepositoryProvider),
    ref.watch(sessionStoreProvider),
  ),
);

final resetPinProvider = Provider<ResetPin>(
  (ref) => ResetPin(ref.watch(authRepositoryProvider)),
);

final changePhoneProvider = Provider<ChangePhone>(
  (ref) => ChangePhone(
    ref.watch(authRepositoryProvider),
    ref.watch(sessionStoreProvider),
  ),
);

final changePinProvider = Provider<ChangePin>(
  (ref) => ChangePin(
    ref.watch(authRepositoryProvider),
    ref.watch(sessionStoreProvider),
  ),
);

/// Nguồn sự thật về đăng nhập. `build()` chính là bước mở lại phiên của
/// Splash: loading → [AuthState] (đã/chưa đăng nhập) hoặc lỗi (đọc kho
/// khóa hỏng; Splash hiện nút thử lại).
final authControllerProvider = AsyncNotifierProvider<AuthController, AuthState>(
  AuthController.new,
  name: 'authController',
  // Không tự thử lại ngầm: Splash cho người dùng bấm "Thử lại".
  retry: (_, _) => null,
);

class AuthController extends AsyncNotifier<AuthState> {
  int _revision = 0;

  @override
  Future<AuthState> build() async {
    final revision = _revision;
    final minimum = ref.read(splashMinDurationProvider);
    final restore = ref.read(restoreSessionProvider);
    // Giữ Splash tối thiểu [minimum] để không nháy.
    final pause = minimum > Duration.zero
        ? Future<void>.delayed(minimum)
        : Future<void>.value();
    final (result, _) = await (restore(), pause).wait;
    if (_revision != revision) {
      return state.value ?? const AuthState.signedOut();
    }
    final restored = switch (result) {
      RestoreSignedOut() => const AuthState.signedOut(),
      RestoreSignedIn(:final session, :final offlineGrace) =>
        AuthState.fromSession(
          session,
          offlineGrace: offlineGrace,
          // Máy này đã đặt PIN thì phải qua /pin/gate; chưa đặt thì vào thẳng
          // (lần đặt PIN gần nhất là lúc đăng ký/quên PIN trên chính máy).
          localPinVerified: !await _hasLocalPin(session),
        ),
    };
    return _revision == revision
        ? restored
        : state.value ?? const AuthState.signedOut();
  }

  Future<bool> _hasLocalPin(AuthSession session) async {
    final hash = await ref
        .read(localPinStoreProvider)
        .readHash(session.user.phone);
    return hash != null && hash.isNotEmpty;
  }

  /// Nhập mã xác nhận. Ném [AuthFailure] để màn hình hiện lỗi. Trả `true`
  /// nếu là tài khoản mới (UI có thể dẫn sang đăng ký tên).
  Future<bool> verifyOtp({required String phone, required String otp}) async {
    final result = await ref.read(verifyOtpProvider)(phone: phone, otp: otp);
    _revision++;
    state = AsyncData(AuthState.fromSession(result.session));
    return result.isNewUser;
  }

  /// Đưa phiên vừa lưu vào state. Luôn coi như đã xác nhận PIN thiết bị:
  /// đường tới đây đều đã chứng thực bằng OTP (đăng nhập số cũ) hoặc vừa đặt
  /// PIN xong (đăng ký / quên PIN) — không cần qua màn gate nữa.
  void activate(AuthSession session, {bool pinVerified = true}) {
    _revision++;
    state = AsyncData(
      AuthState.fromSession(session, localPinVerified: pinVerified),
    );
  }

  /// Người dùng vừa nhập đúng PIN trên thiết bị này → cho vào app.
  void markLocalPinVerified() {
    final cur = state.value;
    if (cur == null || !cur.isSignedIn) return;
    state = AsyncData(
      AuthState(
        user: cur.user,
        loginId: cur.loginId,
        householdId: cur.householdId,
        offlineGrace: cur.offlineGrace,
        localPinVerified: true,
      ),
    );
  }

  /// Interceptor gọi khi gặp 401. `true` = đã có token mới; `false` = phiên
  /// chết (đã xóa đúng phiên bị từ chối). Lỗi tạm thời ném ra ngoài.
  Future<bool> refreshTokens({String? loginId, String? access}) async {
    final before = state.value;
    if (before == null ||
        !before.isSignedIn ||
        (loginId != null && before.loginId != loginId)) {
      throw const SessionChanged();
    }
    try {
      final fresh = await ref.read(refreshSessionProvider)(
        loginId: loginId ?? before.loginId,
        access: access,
      );
      if (!ref.mounted ||
          state.value?.loginId != before.loginId ||
          state.value?.user?.id != fresh.user.id) {
        throw const SessionChanged();
      }
      state = AsyncData(
        AuthState.fromSession(
          fresh,
          localPinVerified: state.value!.localPinVerified,
        ),
      );
      return true;
    } on SessionExpired {
      if (ref.mounted && state.value?.loginId == before.loginId) {
        state = const AsyncData(AuthState.signedOut());
      }
      return false;
    }
  }

  /// Phiên hết hạn hẳn: xóa phiên, router tự đưa về đăng nhập.
  Future<void> expireSession() async {
    final store = ref.read(sessionStoreProvider);
    final login = state.value?.loginId;
    _revision++;
    state = const AsyncData(AuthState.signedOut());
    final session = await store.read();
    if (session != null && session.loginId == login) {
      await store.replace(session, null);
    }
  }

  /// Đăng xuất. Luôn xóa phiên trên máy, kể cả khi offline.
  Future<void> logout() async {
    final logout = ref.read(logoutProvider);
    final login = state.value?.loginId;
    _revision++;
    state = const AsyncData(AuthState.signedOut());
    await logout(loginId: login);
  }

  /// Chủ hộ vừa thiết lập xong (hoặc bỏ qua) → router cho vào /pos.
  Future<void> completeHouseholdSetup() async {
    final loginId = state.value?.loginId;
    final store = ref.read(sessionStoreProvider);
    final session = await store.read();
    if (session != null) {
      if (session.loginId != loginId || session.rotationPending) {
        throw const SessionChanged();
      }
      if (!await store.replace(
        session,
        session.copyWith(user: session.user.copyWith(householdSetupDone: true)),
      )) {
        throw const SessionChanged();
      }
      // Bản giả ghi nhớ để lần đăng nhập sau vào thẳng trang chủ.
      await ref.read(authRepositoryProvider).markHouseholdSetupDone(session);
    }
    final current = state.value;
    if (current?.loginId != loginId) throw const SessionChanged();
    final user = current?.user;
    if (current != null && user != null) {
      state = AsyncData(
        AuthState(
          user: user.copyWith(householdSetupDone: true),
          loginId: current.loginId,
          householdId: current.householdId,
          offlineGrace: current.offlineGrace,
          // Giữ nguyên trạng thái xác nhận PIN: người dùng đã vào được app
          // rồi nên không cần qua gate lại.
          localPinVerified: current.localPinVerified,
        ),
      );
    }
  }
}
