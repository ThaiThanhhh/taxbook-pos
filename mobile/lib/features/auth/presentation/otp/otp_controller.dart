import 'dart:async';
import 'dart:math' as math;

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/entities/otp_guard.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/domain/repositories/otp_guard_store.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_controller.dart';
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
  }) => OtpState(
    challenge: challenge,
    status: status ?? this.status,
    code: code ?? this.code,
    resending: resending ?? this.resending,
    guard: guard ?? this.guard,
    flashing: flashing ?? this.flashing,
    errorVersion: errorVersion ?? this.errorVersion,
    registerFailed: registerFailed ?? this.registerFailed,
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

  /// Token của lần xác nhận mã đăng ký. Chỉ ở RAM, không ghi xuống máy.
  String? _verificationToken;
  Future<void> _loading = Future<void>.value();

  @override
  OtpState build() {
    ref.onDispose(() {
      _debounce?.cancel();
      _flashTimer?.cancel();
    });
    // Route /login/otp chỉ mở khi đã có lần xin mã (xem app_router).
    final challenge = ref.read(loginChallengeProvider)!;
    _loading = _loadGuard(challenge.phone);
    return OtpState(challenge: challenge, status: LoginCodeSent(challenge));
  }

  DateTime get _now => ref.read(clockProvider).nowUtc();
  OtpGuardStore get _store => ref.read(otpGuardStoreProvider);

  bool get _working => _busy || state.resending || state.isVerifying;
  bool get _lockedByGuard => state.isLocked(_now);

  bool get _inputBlocked =>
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
    if (_inputBlocked || state.code.length >= 6) return;
    _setCode(state.code + d);
  }

  void backspace() {
    final c = state.code;
    if (_inputBlocked || c.isEmpty) return;
    _setCode(c.substring(0, c.length - 1));
  }

  /// Dán / autofill: lấy tối đa 6 chữ số đầu tiên, bỏ ký tự khác.
  void setCode(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (_inputBlocked || digits.isEmpty) return;
    _setCode(digits.length > 6 ? digits.substring(0, 6) : digits);
  }

  void _setCode(String code) {
    state = state.copyWith(code: code, status: LoginCodeSent(state.challenge));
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
    if (state.code.length != 6 || _inputBlocked) return;
    if (!ref.read(loginOnlineProvider)) return;

    _busy = true;
    try {
      await _loading;
      if (!ref.mounted || _lockedByGuard) return;
      final phone = state.challenge.phone;
      final code = state.code;
      state = state.copyWith(status: const LoginVerifying());

      final draft = state.challenge.draft;
      final result = await ref.read(verifyOtpProvider)(
        phone: phone,
        otp: code,
        persist: draft == null,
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
        _verificationToken = result.session.accessToken;
        await _finishRegister(draft, phone);
        return;
      }

      state = state.copyWith(
        code: '',
        guard: OtpGuard.empty,
        status: LoginVerified(isNewUser: result.isNewUser),
      );
      ref.read(hapticProvider)();
      ref.read(loginChallengeProvider.notifier).set(null);
      // Tài khoản mới còn phải qua /register nên chưa kích hoạt phiên.
      if (!result.isNewUser) {
        ref.read(authControllerProvider.notifier).activate(result.session);
      }
    } on AuthFailure catch (failure) {
      await _onVerifyFailure(failure);
    } on Exception {
      await _onVerifyFailure(const Unknown());
    } finally {
      _busy = false;
    }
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

  /// Bước 2/2 của đăng ký: mã đã đúng → tạo tài khoản rồi mở phiên (router
  /// tự đưa sang /onboarding vì chưa thiết lập hộ). Token xác nhận chỉ ở RAM.
  Future<void> _finishRegister(RegisterDraft draft, String phone) async {
    final token = _verificationToken;
    if (token == null) {
      _registerFailed(const SessionExpired());
      return;
    }
    try {
      final session = await ref.read(registerProvider)(
        phone: phone,
        fullName: draft.fullName,
        taxCode: draft.taxCode,
        acceptedTermsAt: draft.acceptedTermsAt,
        verificationToken: token,
      );
      if (!ref.mounted) return;
      _verificationToken = null;
      state = state.copyWith(
        code: '',
        guard: OtpGuard.empty,
        registerFailed: false,
        status: const LoginVerified(isNewUser: false),
      );
      ref.read(hapticProvider)();
      ref.read(loginChallengeProvider.notifier).set(null);
      ref.read(registerFormProvider.notifier).reset();
      ref.read(authControllerProvider.notifier).activate(session);
    } on AuthFailure catch (failure) {
      _registerFailed(failure);
    } on Exception {
      _registerFailed(const Unknown());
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

  /// "Thử lại" sau khi mã đúng mà tạo tài khoản lỗi (mất mạng, máy chủ bận).
  /// Không hỏi lại mã.
  Future<void> retryRegister() async {
    final draft = state.challenge.draft;
    if (draft == null || !state.registerFailed || _working) return;
    if (state.failure is PhoneExists) return;
    if (!ref.read(loginOnlineProvider)) return;

    _busy = true;
    state = state.copyWith(status: const LoginVerifying());
    try {
      await _finishRegister(draft, state.challenge.phone);
    } finally {
      _busy = false;
    }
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
    if (_working || state.flashing || _lockedByGuard || state.registerFailed) {
      return false;
    }
    if (!state.canResend(_now)) return false;
    if (!ref.read(loginOnlineProvider)) return false;
    if (channel == OtpChannel.voice &&
        !ref.read(appEnvProvider).otpVoiceEnabled) {
      return false;
    }

    _debounce?.cancel();
    final phone = state.challenge.phone;
    state = state.copyWith(resending: true);
    try {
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
