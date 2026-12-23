import 'dart:async';
import 'dart:math' as math;

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/data/firebase_registration_failure.dart';
import 'package:dt13_pos/features/auth/data/local_pin_store.dart';
import 'package:dt13_pos/features/auth/data/login_coordinator.dart';
import 'package:dt13_pos/features/auth/data/registration_coordinator.dart';
import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/otp_guard_store.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/firebase_login_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/firebase_registration_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Trạng thái M-10b / M-10c. `code` bị xóa sau khi kiểm tra xong; riêng khi
/// sai mã thì giữ [flashing] 600 ms để ô hiện đỏ rồi mới xóa.
final class OtpState {
  const OtpState({
    required this.challenge,
    required this.status,
    this.code = '',
    this.resending = false,
    this.guard = OtpGuard.empty,
    this.flashing = false,
    this.errorVersion = 0,
    this.registerFailed = false,
    this.overflow = false,
  });

  final LoginChallenge challenge;
  final LoginStatus status;
  final String code;
  final bool resending;

  /// Số lần sai + mốc hết khóa (đã lưu xuống kho khóa).
  final OtpGuard guard;

  /// Đang hiện lỗi đỏ trên 6 ô, chờ tự xóa.
  final bool flashing;

  /// Tăng mỗi lần sai để giao diện rung đúng 1 lần cho mỗi lần sai.
  final int errorVersion;

  /// Chỉ khi đăng ký: mã ĐÃ đúng nhưng bước tạo tài khoản lỗi. Mã đã dùng
  /// rồi nên chỉ bấm "Thử lại", không nhập lại mã.
  final bool registerFailed;

  /// Gõ thêm khi đã đủ 6 số. Mã không đổi; con trỏ vẫn ở ô cuối.
  final bool overflow;

  bool get isVerifying => status is LoginVerifying;
  AuthFailure? get failure {
    final s = status;
    return s is LoginFailure ? s.failure : null;
  }

  bool get isExpiredByServer => failure is OtpExpired;
  bool get isWrong => failure is OtpInvalid;

  bool isLocked(DateTime nowUtc) => guard.isLocked(nowUtc);

  /// Được bấm "Gửi lại" khi đã tới mốc, hoặc máy chủ báo mã hết hạn.
  bool canResend(DateTime nowUtc) =>
      !nowUtc.isBefore(challenge.resendAt) || isExpiredByServer;

  OtpState copyWith({
    LoginStatus? status,
    String? code,
    bool? resending,
    OtpGuard? guard,
    bool? flashing,
    int? errorVersion,
    bool? registerFailed,
    bool? overflow,
  }) => OtpState(
    challenge: challenge,
    status: status ?? this.status,
    code: code ?? this.code,
    resending: resending ?? this.resending,
    guard: guard ?? this.guard,
    flashing: flashing ?? this.flashing,
    errorVersion: errorVersion ?? this.errorVersion,
    registerFailed: registerFailed ?? this.registerFailed,
    overflow: overflow ?? this.overflow,
  );
}

final otpControllerProvider =
    NotifierProvider.autoDispose<OtpController, OtpState>(
      OtpController.new,
      name: 'otpController',
    );

class OtpController extends Notifier<OtpState> {
  static const Duration debounce = Duration(milliseconds: 300);

  /// Thời gian ô hiện đỏ rồi tự xóa.
  static const Duration flash = Duration(milliseconds: 600);

  Timer? _debounce;
  Timer? _flashTimer;
  bool _busy = false;
  bool _cancelled = false;
  LoginChallenge? _ownedLogin;
  bool get _current =>
      ref.mounted &&
      !_cancelled &&
      identical(ref.read(loginChallengeProvider), state.challenge);

  void cancelLogin() {
    if (_cancelled || state.challenge.loginAttempt == null) return;
    if (_current) {
      ref.read(loginCoordinatorProvider)?.discard();
      ref.read(loginDraftProvider.notifier).set(null);
      ref.read(loginChallengeProvider.notifier).set(null);
    }
    _cancelled = true;
    _debounce?.cancel();
  }

  Future<void> _loading = Future<void>.value();

  @override
  OtpState build() {
    ref.onDispose(() {
      _debounce?.cancel();
      _flashTimer?.cancel();
    });
    // Route /login/otp chỉ mở khi đã có lần xin mã (xem app_router).
    final challenge = ref.read(loginChallengeProvider)!;
    if (challenge.loginAttempt != null) {
      _ownedLogin = challenge;
      final coordinator = ref.read(loginCoordinatorProvider);
      final challenges = ref.read(loginChallengeProvider.notifier);
      ref.onCancel(() {
        if (_cancelled) return;
        _cancelled = true;
        final previous = _ownedLogin!;
        if (coordinator != null &&
            coordinator.isActive(previous.loginAttempt!)) {
          coordinator.discard();
        }
        scheduleMicrotask(() => challenges.clearLoginIfCurrent(previous));
      });
    }
    _loading = _loadGuard(challenge.phone);
    if (challenge.isFirebaseAutomatic) _scheduleAutomaticVerification();
    return OtpState(challenge: challenge, status: LoginCodeSent(challenge));
  }

  void _scheduleAutomaticVerification() {
    scheduleMicrotask(() {
      if (ref.mounted) unawaited(submit());
    });
  }

  DateTime get _now => ref.read(clockProvider).nowUtc();
  OtpGuardStore get _store => ref.read(otpGuardStoreProvider);

  bool get _working => _busy || state.resending || state.isVerifying;
  bool get _lockedByGuard => state.isLocked(_now);

  bool get _inputBlocked =>
      _cancelled ||
      _working ||
      state.flashing ||
      _lockedByGuard ||
      state.isExpiredByServer ||
      state.registerFailed;

  /// Đọc lại khóa đã lưu (kill app rồi mở lại vẫn còn khóa). Hết giờ khóa
  /// thì cho thử lại; máy chủ vẫn là nơi quyết định cuối.
  Future<void> _loadGuard(String phone) async {
    var guard = await _store.read(phone);
    if (!ref.mounted) return;
    final now = _now;
    if (guard.retryAt != null && !guard.isLocked(now)) {
      guard = OtpGuard.empty;
      await _store.save(phone, guard);
      if (!ref.mounted) return;
    }
    final retryAt = guard.retryAt;
    state = state.copyWith(
      guard: guard,
      status: retryAt != null && guard.isLocked(now)
          ? LoginFailure(OtpLocked(retryAt: retryAt))
          : null,
    );
  }

  void addDigit(String d) {
    if (_inputBlocked) return;
    if (state.code.length >= 6) {
      state = state.copyWith(overflow: true);
      return;
    }
    _setCode(state.code + d);
  }

  void backspace() {
    final c = state.code;
    if (_inputBlocked) return;
    if (state.overflow && c.length >= 6) {
      state = state.copyWith(overflow: false);
      return;
    }
    if (c.isEmpty) return;
    _setCode(c.substring(0, c.length - 1));
  }

  /// Dán / autofill: lấy tối đa 6 chữ số đầu tiên, bỏ ký tự khác.
  void setCode(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (_inputBlocked || digits.isEmpty) return;
    _setCode(digits.length > 6 ? digits.substring(0, 6) : digits);
  }

  void _setCode(String code) {
    state = state.copyWith(
      code: code,
      status: LoginCodeSent(state.challenge),
      overflow: false,
    );
    _debounce?.cancel();
    // Đủ 6 số → tự gửi sau 300ms. Nhập/dán dồn dập chỉ còn một lần gọi.
    if (code.length == 6) {
      _debounce = Timer(debounce, () => unawaited(submit()));
    }
  }

  /// Gửi mã đi kiểm tra. Cờ `_busy` đặt TRƯỚC mọi `await`, nên dù gọi từ tự
  /// gửi, phím ✓ hay nhập nhanh, API chỉ được gọi một lần cho mỗi lần nhập.
  /// Đang khóa thì không bao giờ gọi API.
  Future<void> submit() async {
    _debounce?.cancel();
    if ((state.code.length != 6 && !state.challenge.isFirebaseAutomatic) ||
        _inputBlocked) {
      return;
    }
    if (!ref.read(loginOnlineProvider)) return;

    _busy = true;
    try {
      await _loading;
      if (!ref.mounted || _lockedByGuard) return;
      final phone = state.challenge.phone;
      final code = state.code;
      state = state.copyWith(status: const LoginVerifying());

      final draft = state.challenge.draft;
      final login = state.challenge.loginAttempt;
      if (login != null) {
        if (_current) await _verifyLogin(login, code);
        return;
      }
      final firebaseAttempt = state.challenge.firebaseAttempt;
      if (firebaseAttempt != null) {
        await _verifyFirebase(firebaseAttempt, draft, code);
        return;
      }

      // Luôn persist: false ở đây; chỉ lưu phiên SAU KHI biết isNewUser và
      // tài khoản thật sự tồn tại (tránh lưu session giả khi số lạ nhập từ
      // màn đăng nhập rồi tắt app giữa chừng → mở lại bị kẹt ở onboarding).
      final result = await ref.read(verifyOtpProvider)(
        phone: phone,
        otp: code,
        persist: false,
      );
      if (!ref.mounted) return;
      await _store.save(phone, OtpGuard.empty);
      if (!ref.mounted) return;

      if (draft != null) {
        // Số đã có tài khoản mà vẫn qua được bước mã: không mở phiên người khác.
        if (!result.isNewUser) {
          _registerFailed(const PhoneExists());
          return;
        }
        // Mã đúng: chuyển sang bước kế của đăng ký.
        // - draft có PIN (luồng mới): sang màn nhập thông tin hộ.
        // - draft chưa có PIN (form cũ): sang màn đặt PIN.
        // Token xác nhận để ở RAM (provider riêng) vì màn mã sẽ bị hủy.
        ref
            .read(registerPendingProvider.notifier)
            .set(
              RegisterPending(
                phone: phone,
                draft: draft,
                verificationToken: result.session.accessToken,
              ),
            );
        state = state.copyWith(
          code: '',
          guard: OtpGuard.empty,
          status: draft.pin == null
              ? const LoginAwaitingPin()
              : const LoginAwaitingInfo(),
        );
        ref.read(hapticProvider)();
        // Dọn nháp đăng nhập (nếu còn từ lần thử trước): từ đây là luồng
        // đăng ký, không được phép dùng nháp đó nữa.
        ref.read(loginDraftProvider.notifier).set(null);
        return;
      }

      state = state.copyWith(
        code: '',
        guard: OtpGuard.empty,
        status: LoginVerified(isNewUser: result.isNewUser),
      );
      ref.read(hapticProvider)();
      ref.read(loginChallengeProvider.notifier).set(null);
      // Chỉ tin nháp đăng nhập khi nó cùng số với lần xin mã này: nháp của
      // một lần thử khác (số khác) phải bị bỏ, nếu không sẽ ghi hash PIN
      // cho sai số rồi khóa PIN đúng của người dùng.
      final loginDraft = ref.read(loginDraftProvider);
      final usableDraft = loginDraft != null && loginDraft.phone == phone
          ? loginDraft
          : null;
      if (!result.isNewUser) {
        // persist:false ở trên → tự lưu phiên cho luồng đăng nhập.
        await ref.read(sessionStoreProvider).save(result.session);
        if (!ref.mounted) return;
        // Lưu PIN hash nếu thiết bị chưa có (đăng nhập từ thiết bị mới).
        if (usableDraft != null) {
          final stored = await ref
              .read(localPinStoreProvider)
              .readHash(usableDraft.phone);
          if (!ref.mounted) return;
          if (stored == null) {
            await ref
                .read(localPinStoreProvider)
                .saveHash(usableDraft.phone, PinHasher.hash(usableDraft.pin));
            if (!ref.mounted) return;
          }
        }
        ref
            .read(authControllerProvider.notifier)
            .activate(result.session, pinVerified: true);
      }
      // Dọn nháp ở mọi lối ra: số mới chuyển sang đăng ký, số cũ đã lưu
      // hash ở trên; giữ lại sẽ làm "Đổi số" nhắm sai màn lần sau.
      ref.read(loginDraftProvider.notifier).set(null);
    } on AuthFailure catch (failure) {
      await _onVerifyFailure(failure);
    } on Exception {
      await _onVerifyFailure(const Unknown());
    } finally {
      _busy = false;
    }
  }

  void _restartLogin() {
    if (!_current) return;
    cancelLogin();
    state = state.copyWith(
      code: '',
      resending: false,
      status: const LoginFailure(SessionExpired()),
    );
  }

  Future<void> _verifyLogin(LoginAttempt attempt, String code) async {
    final coordinator = ref.read(loginCoordinatorProvider);
    final draft = ref.read(loginDraftProvider);
    if (coordinator == null || draft == null || draft.phone != attempt.phone) {
      _restartLogin();
      return;
    }
    try {
      final session = await coordinator.verify(
        attempt: attempt,
        smsCode: state.challenge.isFirebaseAutomatic ? null : code,
      );
      if (!_current) return;
      await _store.save(attempt.phone, OtpGuard.empty);
      if (!_current) return;
      await ref
          .read(localPinStoreProvider)
          .saveHash(attempt.phone, PinHasher.hash(draft.pin));
      if (!_current) return;
      final sessions = ref.read(sessionStoreProvider);
      try {
        await sessions.save(session);
      } catch (_) {
        await sessions.clear();
        rethrow;
      }
      if (!_current) {
        if ((await sessions.read())?.accessToken == session.accessToken) {
          await sessions.clear();
        }
        return;
      }
      ref.read(loginDraftProvider.notifier).set(null);
      ref.read(loginChallengeProvider.notifier).set(null);
      state = state.copyWith(
        code: '',
        guard: OtpGuard.empty,
        status: const LoginVerified(isNewUser: false),
      );
      ref
          .read(authControllerProvider.notifier)
          .activate(session, pinVerified: true);
      ref.read(hapticProvider)();
    } catch (error) {
      if (!_current) return;
      if (!coordinator.isActive(attempt) || error is OtpExpired) {
        _restartLogin();
        return;
      }
      await _onVerifyFailure(error is AuthFailure ? error : const Unknown());
    }
  }

  Future<void> _verifyFirebase(
    RegistrationAttempt attempt,
    RegisterDraft? draft,
    String code,
  ) async {
    if (draft?.pin == null) throw const Unknown();

    final verified = await runRegistration(
      () => ref
          .read(registrationCoordinatorProvider)!
          .verifyOtp(
            attempt: attempt,
            smsCode: state.challenge.isFirebaseAutomatic ? null : code,
          ),
      _now,
    );
    if (!ref.mounted) return;
    await _store.save(attempt.phone, OtpGuard.empty);
    if (!ref.mounted) return;

    ref
        .read(registerPendingProvider.notifier)
        .set(
          RegisterPending.firebase(
            phone: attempt.phone,
            draft: draft!,
            verified: verified,
          ),
        );
    ref.read(loginDraftProvider.notifier).set(null);
    ref.read(hapticProvider)();
    state = state.copyWith(
      code: '',
      guard: OtpGuard.empty,
      status: const LoginAwaitingInfo(),
    );
  }

  /// Tính lại bộ đếm sau một lần xác minh thất bại.
  ///
  /// Không tiết lộ SĐT có tồn tại hay không: "không có tài khoản" và "đã có
  /// tài khoản" khi xác minh được xử lý y như sai mã.
  Future<void> _onVerifyFailure(AuthFailure failure) async {
    if (!ref.mounted) return;
    final phone = state.challenge.phone;
    final now = _now;
    final old = state.guard;
    var f = failure;
    var guard = old;

    if (f is OtpInvalid && state.challenge.isFirebase) {
      f = OtpInvalid(
        remaining: math.max(0, OtpPolicy.maxAttempts - old.used - 1),
      );
    }
    if (f is PhoneNotFound || f is PhoneExists) {
      f = OtpInvalid(remaining: OtpPolicy.maxAttempts - old.used - 1);
    }
    if (f is OtpInvalid) {
      // Lấy số lớn hơn giữa "đếm trên máy" và "máy chủ báo": không bao giờ
      // cho thêm lần thử nhờ một phản hồi thiếu số.
      final used = math.min(
        OtpPolicy.maxAttempts,
        math.max(old.used + 1, OtpPolicy.maxAttempts - f.remaining),
      );
      guard = used >= OtpPolicy.maxAttempts
          ? OtpGuard(used: used, retryAt: now.add(OtpPolicy.lockDuration))
          : OtpGuard(used: used);
    } else if (f is OtpLocked) {
      guard = OtpGuard(used: OtpPolicy.maxAttempts, retryAt: f.retryAt);
    }

    if (guard != old) await _store.save(phone, guard);
    if (!ref.mounted) return;

    final wrong = f is OtpInvalid || f is OtpLocked;
    state = state.copyWith(
      // Sai mã: giữ mã để 6 ô hiện đỏ rồi tự xóa sau 600 ms.
      code: wrong ? state.code : '',
      guard: guard,
      status: LoginFailure(f),
      flashing: wrong,
      errorVersion: wrong ? state.errorVersion + 1 : null,
    );
    if (wrong) {
      ref.read(errorHapticProvider)();
      _flashTimer?.cancel();
      _flashTimer = Timer(flash, () {
        if (ref.mounted) state = state.copyWith(code: '', flashing: false);
      });
    }
  }

  void _registerFailed(AuthFailure failure) {
    if (!ref.mounted) return;
    state = state.copyWith(
      code: '',
      registerFailed: true,
      status: LoginFailure(failure),
    );
  }

  /// Hết giờ khóa theo đồng hồ máy → cho nhập lại (máy chủ quyết định cuối).
  void unlockElapsed() {
    final guard = state.guard;
    if (guard.retryAt == null || guard.isLocked(_now)) return;
    unawaited(_store.save(state.challenge.phone, OtpGuard.empty));
    state = state.copyWith(
      guard: OtpGuard.empty,
      code: '',
      flashing: false,
      status: LoginCodeSent(state.challenge),
    );
  }

  /// Xin mã mới. Trả `false` (không gọi API) nếu chưa tới giờ, đang bận,
  /// đang khóa hoặc mất mạng. Thành công thì đếm lại từ đầu và đặt lại số
  /// lần thử THEO PHẢN HỒI máy chủ.
  Future<bool> resend({OtpChannel channel = OtpChannel.sms}) async {
    if (_cancelled ||
        _working ||
        state.flashing ||
        _lockedByGuard ||
        state.registerFailed) {
      return false;
    }
    if (!state.canResend(_now)) return false;
    if (!ref.read(loginOnlineProvider)) return false;
    if (channel == OtpChannel.voice &&
        (state.challenge.isFirebase ||
            !ref.read(appEnvProvider).otpVoiceEnabled)) {
      return false;
    }

    _debounce?.cancel();
    final phone = state.challenge.phone;
    state = state.copyWith(resending: true);
    try {
      final attempt = state.challenge.firebaseAttempt;
      final login = state.challenge.loginAttempt;
      if (attempt != null || login != null) {
        await _loading;
        if (!ref.mounted) return false;
        if (_lockedByGuard) {
          state = state.copyWith(resending: false);
          return false;
        }
        final LoginChallenge challenge;
        if (login != null) {
          if (!_current) return false;
          final coordinator = ref.read(loginCoordinatorProvider);
          if (coordinator == null || !coordinator.isActive(login)) {
            _restartLogin();
            return false;
          }
          try {
            final next = await coordinator.resend(login);
            if (!_current) return false;
            challenge = LoginChallenge.fromFirebaseLogin(next);
            _ownedLogin = challenge;
          } on AuthFailure catch (failure) {
            if (!_current) return false;
            if (failure is OtpExpired || !coordinator.isActive(login)) {
              _restartLogin();
              return false;
            }
            rethrow;
          }
        } else {
          final next = await runRegistration(
            () => ref.read(registrationCoordinatorProvider)!.resend(attempt!),
            _now,
          );
          if (!ref.mounted) return false;
          challenge = LoginChallenge.fromFirebase(
            next,
            _now,
            draft: state.challenge.draft!,
          );
        }
        ref.read(loginChallengeProvider.notifier).set(challenge);
        state = OtpState(
          challenge: challenge,
          status: LoginCodeSent(challenge),
          guard: state.guard,
          errorVersion: state.errorVersion,
        );
        if (challenge.isFirebaseAutomatic) _scheduleAutomaticVerification();
        return true;
      }

      final response = await ref.read(requestOtpProvider)(
        phone,
        channel: channel,
        purpose: state.challenge.isRegister
            ? OtpPurpose.register
            : OtpPurpose.login,
      );
      if (!ref.mounted) return false;
      final challenge = LoginChallenge.fromResponse(
        phone,
        response,
        _now,
        draft: state.challenge.draft,
      );

      // Máy chủ nói còn mấy lần thì tin; không nói thì GIỮ số đã dùng
      // (không tự cho thêm lần thử → không có đường reset để dò mã).
      final left = response.attemptsLeft;
      final guard = left == null
          ? OtpGuard(used: state.guard.used)
          : OtpGuard(
              used: (OtpPolicy.maxAttempts - left).clamp(
                0,
                OtpPolicy.maxAttempts - 1,
              ),
            );
      await _store.save(phone, guard);
      if (!ref.mounted) return false;

      ref.read(loginChallengeProvider.notifier).set(challenge);
      state = OtpState(
        challenge: challenge,
        status: LoginCodeSent(challenge),
        guard: guard,
        errorVersion: state.errorVersion,
      );
      return true;
    } on AuthFailure catch (failure) {
      await _failResend(failure);
    } on Exception {
      await _failResend(const Unknown());
    }
    return false;
  }

  Future<void> _failResend(AuthFailure failure) async {
    if (!ref.mounted) return;
    var guard = state.guard;
    if (failure is OtpLocked) {
      guard = OtpGuard(used: OtpPolicy.maxAttempts, retryAt: failure.retryAt);
      await _store.save(state.challenge.phone, guard);
      if (!ref.mounted) return;
    }
    state = state.copyWith(
      resending: false,
      guard: guard,
      status: LoginFailure(failure),
    );
  }
}
