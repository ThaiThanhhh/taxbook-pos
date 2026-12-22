import 'dart:io';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/router/auth_redirect.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/fake_auth_repository.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/memory_otp_guard_store.dart';
import 'package:dt13_pos/features/auth/data/pin_gate_store.dart';
import 'package:dt13_pos/features/auth/domain/entities/auth_session.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/login/login_page.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_page.dart';
import 'package:dt13_pos/features/auth/presentation/phone/phone_page.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/register/auth_register_page.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_info_page.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_page.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_pin_page.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'auth_fakes.dart';

Future<void> loadAuthGoldenFonts() async {
  final separator = Platform.pathSeparator;
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null || flutterRoot.isEmpty) {
    throw StateError(
      'FLUTTER_ROOT is required to load the pinned Material Icons font.',
    );
  }
  final materialIconsPath =
      '$flutterRoot${separator}bin${separator}cache${separator}artifacts'
      '${separator}material_fonts${separator}materialicons-regular.otf';
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      File(
        materialIconsPath,
      ).readAsBytes().then<ByteData>(ByteData.sublistView),
    );
  await icons.load();

  final loader = FontLoader('BeVietnamPro')
    ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Medium.ttf'))
    ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-SemiBold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/BeVietnamPro-Bold.ttf'));
  await loader.load();
}

/// Một lần gọi đăng ký đã ghi lại.
final class RegisterCall {
  const RegisterCall({
    required this.phone,
    required this.fullName,
    required this.acceptedTermsAt,
    this.pin = '',
    this.taxCode,
  });

  final String phone;
  final String fullName;
  final String? taxCode;
  final DateTime acceptedTermsAt;
  final String pin;
}

/// Repo giả có đếm số lần gọi, có thể chậm và có thể báo lỗi.
final class CountingAuthRepository extends FakeAuthRepository {
  CountingAuthRepository(super.now, {this.latency = Duration.zero});

  final Duration latency;
  int requests = 0;
  int verifies = 0;
  final List<OtpChannel> channels = [];
  AuthFailure? requestFailure;

  /// Nếu đặt, mọi lần xác minh đều ném lỗi này (vd. mã hết hạn).
  AuthFailure? verifyFailure;

  /// Giả lập máy chủ không báo `attemptsLeft` khi xin mã.
  bool hideAttemptsLeft = false;

  /// Ghi lại các lần gọi đăng ký (để kiểm nội dung gửi đi).
  final List<RegisterCall> registers = [];

  /// Nếu đặt, lệnh đăng ký ném lỗi này (vd. mất mạng giữa chừng).
  AuthFailure? registerFailure;

  /// Ghi lại các lần xin mã theo mục đích.
  final List<OtpPurpose> purposes = [];

  @override
  Future<AuthSession> register({
    required String phone,
    required String fullName,
    required DateTime acceptedTermsAt,
    required String verificationToken,
    required String pin,
    String? taxCode,
  }) async {
    registers.add(
      RegisterCall(
        phone: phone,
        fullName: fullName,
        taxCode: taxCode,
        acceptedTermsAt: acceptedTermsAt,
        pin: pin,
      ),
    );
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final failure = registerFailure;
    if (failure != null) throw failure;
    return super.register(
      phone: phone,
      fullName: fullName,
      acceptedTermsAt: acceptedTermsAt,
      verificationToken: verificationToken,
      pin: pin,
      taxCode: taxCode,
    );
  }

  @override
  Future<OtpChallenge> requestOtp(
    String phone, {
    OtpChannel channel = OtpChannel.sms,
    OtpPurpose purpose = OtpPurpose.login,
  }) async {
    requests++;
    channels.add(channel);
    purposes.add(purpose);
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final failure = requestFailure;
    if (failure != null) throw failure;
    final real = await super.requestOtp(
      phone,
      channel: channel,
      purpose: purpose,
    );
    if (!hideAttemptsLeft) return real;
    return OtpChallenge(
      resendAfter: real.resendAfter,
      expiresIn: real.expiresIn,
    );
  }

  @override
  Future<VerifyOtpResult> verifyOtp({
    required String phone,
    required String otp,
  }) async {
    verifies++;
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final failure = verifyFailure;
    if (failure != null) throw failure;
    return super.verifyOtp(phone: phone, otp: otp);
  }
}

const AppEnv loginTestEnv = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost:3000/api/v1',
  enableFakeAuth: true,
  enableHttpLog: false,
);

const AppEnv loginTestEnvVoice = AppEnv(
  flavor: Flavor.dev,
  apiBaseUrl: 'http://localhost:3000/api/v1',
  enableFakeAuth: true,
  enableHttpLog: false,
  otpVoiceEnabled: true,
);

final _onlineProvider = NotifierProvider<_OnlineNotifier, bool>(
  _OnlineNotifier.new,
);

class _OnlineNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;
}

/// Prefs onboarding trong RAM cho test.
final class MemoryOnboardingPrefs implements OnboardingPrefs {
  int markCalls = 0;
  BusinessSetup? savedSetup;

  @override
  Future<bool> isDone() async => markCalls > 0;

  @override
  Future<void> markDone() async => markCalls++;

  @override
  Future<void> saveSetup(BusinessSetup setup) async => savedSetup = setup;

  @override
  Future<BusinessSetup?> readSetup() async => savedSetup;
}

/// Mọi thứ M-10a/b cần, đã nối bằng đồ giả. Không chạm mạng hay plugin.
class LoginHarness {
  /// [guards] và [clock] truyền vào để mô phỏng "kill app rồi mở lại":
  /// dựng harness mới nhưng dùng chung kho khóa và đồng hồ.
  LoginHarness({
    bool online = true,
    bool voice = false,
    Duration latency = Duration.zero,
    MemoryOtpGuardStore? guards,
    FakeClock? clock,
    MemoryLocalPinStore? localPins,
    MemoryPinGateStore? pinGates,
    MemoryOnboardingPrefs? onboarding,
  }) : clock = clock ?? FakeClock(t0),
       guards = guards ?? MemoryOtpGuardStore(),
       store = MemorySessionStore(),
       localPins = localPins ?? MemoryLocalPinStore(),
       pinGates = pinGates ?? MemoryPinGateStore(),
       onboarding = onboarding ?? MemoryOnboardingPrefs() {
    repo = CountingAuthRepository(() => this.clock.now, latency: latency);
    container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(
          voice ? loginTestEnvVoice : loginTestEnv,
        ),
        otpGuardStoreProvider.overrideWithValue(this.guards),
        errorHapticProvider.overrideWithValue(() => errorHaptics++),
        clockProvider.overrideWithValue(this.clock),
        splashMinDurationProvider.overrideWithValue(Duration.zero),
        sessionStoreProvider.overrideWithValue(store),
        authRepositoryProvider.overrideWithValue(repo),
        loginOnlineProvider.overrideWith((ref) => ref.watch(_onlineProvider)),
        hapticProvider.overrideWithValue(() => haptics++),
        localPinStoreProvider.overrideWithValue(this.localPins),
        pinGateStoreProvider.overrideWithValue(this.pinGates),
        onboardingPrefsProvider.overrideWithValue(this.onboarding),
      ],
    );
    container.read(_onlineProvider.notifier).set(online);
    addTearDown(container.dispose);
  }

  final FakeClock clock;
  final MemorySessionStore store;
  final MemoryOtpGuardStore guards;
  final MemoryLocalPinStore localPins;
  final MemoryPinGateStore pinGates;
  final MemoryOnboardingPrefs onboarding;
  late final CountingAuthRepository repo;
  late final ProviderContainer container;
  int haptics = 0;
  int errorHaptics = 0;

  /// Bật/tắt mạng giữa chừng (như người dùng bật lại Wi-Fi).
  void setOnline(bool value) {
    container.read(_onlineProvider.notifier).set(value);
  }

  /// Đặt sẵn lần xin mã như thể M-10a đã chạy xong.
  void seedChallenge({String phone = '0901234567'}) {
    container
        .read(loginChallengeProvider.notifier)
        .set(
          LoginChallenge(
            phone: phone,
            resendAt: clock.now.add(const Duration(seconds: 60)),
            expiresAt: clock.now.add(const Duration(seconds: 300)),
          ),
        );
  }
}

/// Dựng M-10a / M-10b trong router thật của go_router với khung 390×844.
///
/// [full] = bật luồng đăng ký đầy đủ: `/register` là M-10d thật, router có
/// guard `authRedirect` thật, `/onboarding` và `/pos` là màn giả.
Future<GoRouter> pumpLoginApp(
  WidgetTester tester,
  LoginHarness h, {
  String location = AppRoutes.login,
  bool full = false,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  Widget stub(String t) => Scaffold(body: Text(t));
  _AuthNotifier? notifier;
  if (full) {
    // Chờ mở phiên xong (chưa đăng nhập) trước khi dựng router.
    await h.container.read(authControllerProvider.future);
    notifier = _AuthNotifier(h.container);
    addTearDown(notifier.dispose);
  }

  final router = GoRouter(
    initialLocation: location,
    refreshListenable: notifier,
    redirect: full
        ? (_, state) => authRedirect(
            h.container.read(authControllerProvider),
            state.uri.path,
          )
        : null,
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => stub('SPLASH')),
      GoRoute(path: AppRoutes.welcome, builder: (_, _) => stub('WELCOME')),
      GoRoute(path: AppRoutes.authLogin, builder: (_, _) => const LoginPage()),
      GoRoute(
        path: AppRoutes.authRegister,
        builder: (_, _) =>
            full ? const AuthRegisterPage() : stub('AUTH_REGISTER'),
      ),
      GoRoute(
        path: AppRoutes.registerInfo,
        builder: (_, _) =>
            full ? const RegisterInfoPage() : stub('REGISTER_INFO'),
      ),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const PhonePage()),
      GoRoute(path: AppRoutes.loginOtp, builder: (_, _) => const OtpPage()),
      GoRoute(
        path: AppRoutes.register,
        builder: (_, state) => full
            ? RegisterPage(
                prefillPhone: state.extra is String
                    ? state.extra as String
                    : null,
              )
            : stub('REGISTER'),
      ),
      GoRoute(path: AppRoutes.support, builder: (_, _) => stub('SUPPORT')),
      GoRoute(path: AppRoutes.pinForgot, builder: (_, _) => stub('FORGOT_PIN')),
      GoRoute(
        path: AppRoutes.registerPin,
        builder: (_, _) =>
            full ? const RegisterPinPage() : stub('REGISTER_PIN'),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => stub('ONBOARDING'),
      ),
      GoRoute(path: AppRoutes.home, builder: (_, _) => stub('HOME')),
      GoRoute(path: AppRoutes.sales, builder: (_, _) => stub('POS')),
      GoRoute(path: AppRoutes.pinGate, builder: (_, _) => stub('PIN_GATE')),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  return router;
}

/// Báo cho router chạy lại guard khi trạng thái đăng nhập đổi.
class _AuthNotifier extends ChangeNotifier {
  _AuthNotifier(ProviderContainer c) {
    _sub = c.listen(authControllerProvider, (_, _) => notifyListeners());
  }

  late final ProviderSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}

/// Gỡ cây widget để các Timer đếm ngược được hủy trước khi test kết thúc.
Future<void> unmount(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

Future<void> tapKeys(WidgetTester tester, String digits) async {
  for (final d in digits.split('')) {
    await tester.tap(find.byKey(ValueKey('numpad-$d')));
    await tester.pump();
  }
}
