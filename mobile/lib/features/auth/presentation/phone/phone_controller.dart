import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Trạng thái form M-10a. `digits` chỉ nằm trong RAM, mất khi rời màn.
final class PhoneFormState {
  const PhoneFormState({
    this.digits = '',
    this.status = const LoginInitial(),
    this.retryAt,
    this.overflow = false,
  });

  final String digits;
  final LoginStatus status;

  /// Có giá trị khi bị RateLimited: tới mốc này mới được xin mã lại (UTC).
  final DateTime? retryAt;

  /// Gõ thêm khi đã đủ 10 số.
  final bool overflow;

  String? get phone => PhoneValidator.normalize(digits);
  bool get isValid => phone != null;
  bool get isSending => status is LoginSending;
  bool get showFormatError => PhoneValidator.hasFormatError(digits);
  bool get isRateLimited {
    final s = status;
    return retryAt != null && s is LoginFailure && s.failure is RateLimited;
  }

  PhoneFormState copyWith({
    String? digits,
    LoginStatus? status,
    DateTime? retryAt,
    bool? overflow,
  }) => PhoneFormState(
    digits: digits ?? this.digits,
    status: status ?? this.status,
    retryAt: retryAt,
    overflow: overflow ?? this.overflow,
  );
}

final phoneControllerProvider =
    NotifierProvider.autoDispose<PhoneController, PhoneFormState>(
      PhoneController.new,
      name: 'phoneController',
    );

class PhoneController extends Notifier<PhoneFormState> {
  @override
  PhoneFormState build() => const PhoneFormState();

  void addDigit(String d) {
    if (state.isSending) return;
    if (state.digits.length >= PhoneValidator.length) {
      state = state.copyWith(overflow: true);
      return;
    }
    state = PhoneFormState(digits: state.digits + d);
  }

  void backspace() {
    final s = state.digits;
    if (state.isSending || s.isEmpty) return;
    state = PhoneFormState(digits: s.substring(0, s.length - 1));
  }

  /// Hết thời gian chờ RateLimited → mở lại phím →.
  void rateLimitElapsed() {
    if (state.isRateLimited) state = PhoneFormState(digits: state.digits);
  }

  /// Xin mã. Bỏ qua khi số sai, đang gửi, hoặc mất mạng (UI đã khóa phím).
  Future<void> submit() async {
    final phone = state.phone;
    if (phone == null || state.isSending || state.isRateLimited) return;
    if (!ref.read(loginOnlineProvider)) return;

    state = PhoneFormState(digits: state.digits, status: const LoginSending());
    try {
      final response = await ref.read(requestOtpProvider)(phone);
      if (!ref.mounted) return;
      final challenge = LoginChallenge.fromResponse(
        phone,
        response,
        ref.read(clockProvider).nowUtc(),
      );
      ref.read(loginChallengeProvider.notifier).set(challenge);
      state = PhoneFormState(
        digits: state.digits,
        status: LoginCodeSent(challenge),
      );
    } on AuthFailure catch (failure) {
      _fail(failure);
    } on Exception {
      _fail(const Unknown());
    }
  }

  void _fail(AuthFailure failure) {
    if (!ref.mounted) return;
    state = PhoneFormState(
      digits: state.digits,
      status: LoginFailure(failure),
      retryAt: failure is RateLimited
          ? ref.read(clockProvider).nowUtc().add(failure.retryAfter)
          : null,
    );
  }
}
