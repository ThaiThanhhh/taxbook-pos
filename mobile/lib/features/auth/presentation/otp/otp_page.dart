import 'dart:async';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/domain/repositories/auth_repository.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/otp/otp_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/countdown_chip.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_error_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/register_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-10b / M-10c · Nhập mã xác nhận và các lỗi của nó, cùng một route để
/// giữ nguyên bàn phím số. Một hành động chính: phím ✓ (tự gửi khi đủ 6 số).
class OtpPage extends ConsumerStatefulWidget {
  const OtpPage({super.key});

  static const String offlineText = 'Cần có mạng để xác nhận mã';

  @override
  ConsumerState<OtpPage> createState() => _OtpPageState();
}

class _OtpPageState extends ConsumerState<OtpPage> {
  /// Ô ẩn chỉ để nhận autofill mã từ tin nhắn (AutofillHints.oneTimeCode).
  /// Không xin quyền đọc SMS; hệ điều hành chủ động điền.
  final TextEditingController _autofill = TextEditingController();

  @override
  void dispose() {
    _autofill.clear();
    _autofill.dispose();
    super.dispose();
  }

  void _onAutofill(String text) {
    if (text.isEmpty) return;
    ref.read(otpControllerProvider.notifier).setCode(text);
    _autofill.clear();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted || data?.text == null) return;
    ref.read(otpControllerProvider.notifier).setCode(data!.text!);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(otpControllerProvider.select((s) => s.status), (_, status) {
      final phone = ref.read(otpControllerProvider).challenge.phone;
      if (status is LoginFailure &&
          status.failure is SessionExpired &&
          ref.read(otpControllerProvider).challenge.loginAttempt != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Vui lòng đăng nhập lại.')),
        );
        context.go(AppRoutes.authLogin);
        return;
      }
      if (status is LoginVerified && status.isNewUser) {
        // Đăng nhập bằng số chưa có tài khoản → đưa sang màn đăng ký mới.
        context.go(AppRoutes.authRegister, extra: phone);
      }
      if (status is LoginAwaitingInfo) {
        // Mã đúng (đăng ký) → nhập thông tin hộ.
        context.go(AppRoutes.registerInfo);
      }
      if (status is LoginAwaitingPin) {
        // Luồng cũ (RegisterPage cũ): đặt PIN rồi mới tạo tài khoản.
        context.go(AppRoutes.registerPin);
      }
    });

    final state = ref.watch(otpControllerProvider);
    final controller = ref.read(otpControllerProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final voice =
        ref.watch(appEnvProvider).otpVoiceEnabled &&
        !state.challenge.isFirebase;
    final nowUtc = ref.read(clockProvider).nowUtc;
    final busy = state.isVerifying || state.resending;

    final failure = state.failure;
    final locked = state.isLocked(nowUtc());
    final expired = state.isExpiredByServer;
    final wrong = state.flashing;
    final registering = state.challenge.isRegister;
    final regFailed = state.registerFailed;
    final canType = !locked && !expired && !regFailed;
    // Đăng ký: "Đổi số" quay về màn đăng ký (giữ nguyên dữ liệu), không về
    // màn nhập số. Đăng ký: nháp mới (có PIN) → /auth/register, nháp cũ →
    // /register. Đăng nhập: nháp mới → /auth/login, luồng cũ → /login/phone.
    final backTarget = registering
        ? (state.challenge.draft?.pin != null
              ? AppRoutes.authRegister
              : AppRoutes.register)
        : (ref.read(loginDraftProvider) != null
              ? AppRoutes.authLogin
              : AppRoutes.login);
    void changePhone() {
      controller.cancelLogin();
      context.go(backTarget);
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            if (!online) const OfflineBanner(text: OtpPage.offlineText),
            if (registering)
              RegisterStepHeader(step: 2, onBack: busy ? () {} : changePhone),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Nhập mã xác nhận',
                      style: AppTypography.headlineSmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          state.challenge.isFirebaseAutomatic
                              ? 'Xác thực tự động · '
                              : 'Đã gửi tới ${state.challenge.phoneMasked} · ',
                          style: AppTypography.bodyMedium.copyWith(
                            color: AppColors.muted,
                          ),
                        ),
                        // Đổi số luôn dùng được, kể cả khi đang khóa.
                        _Link(
                          'Đổi số',
                          onPressed:
                              busy && state.challenge.loginAttempt == null
                              ? null
                              : changePhone,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: OtpBoxes(
                        code: state.code,
                        dimmed: state.isVerifying || locked,
                        hasError: wrong || state.overflow,
                        focused: canType,
                        errorVersion: state.errorVersion,
                      ),
                    ),
                    if (state.overflow && !wrong) ...[
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          'Mã xác nhận chỉ gồm 6 số',
                          style: AppTypography.bodyMedium.copyWith(
                            fontSize: 14,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    ],
                    // Ô ẩn nhận autofill từ SMS (1×1 px, không có bàn phím).
                    SizedBox(
                      width: 1,
                      height: 1,
                      child: Opacity(
                        opacity: 0,
                        child: AutofillGroup(
                          child: TextField(
                            controller: _autofill,
                            keyboardType: TextInputType.none,
                            autofillHints: const [AutofillHints.oneTimeCode],
                            enableInteractiveSelection: false,
                            onChanged: _onAutofill,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (regFailed)
                      _RegisterFailedBlock(
                        failure: failure,
                        nowUtc: nowUtc,
                        onLogin: () => context.go(AppRoutes.login),
                      )
                    else if (locked)
                      OtpLockedBlock(
                        retryAt: state.guard.retryAt!,
                        nowUtc: nowUtc,
                        onElapsed: controller.unlockElapsed,
                      )
                    else if (failure is OtpInvalid)
                      OtpWrongBlock(attemptsLeft: state.guard.left)
                    else if (expired)
                      OtpExpiredBlock(
                        busy: state.resending,
                        onResend: online
                            ? () => unawaited(controller.resend())
                            : null,
                      )
                    else if (failure != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          authFailureText(failure, nowUtc: nowUtc()),
                          style: AppTypography.bodyMedium.copyWith(
                            fontSize: 14,
                            color: AppColors.error,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    // Đang khóa hoặc hết hạn thì không cho xin mã ở đây
                    // (khóa: chờ hết giờ; hết hạn: đã có nút "Gửi mã mới").
                    if (canType)
                      _ResendArea(
                        state: state,
                        online: online,
                        busy: busy,
                        voice: voice,
                        nowUtc: nowUtc,
                        onResend: (c) =>
                            unawaited(controller.resend(channel: c)),
                        onPaste: busy ? null : _paste,
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Link(
                          'Cần giúp đỡ?',
                          icon: Icons.help_outline,
                          onPressed:
                              busy && state.challenge.loginAttempt != null
                              ? null
                              : () => context.push(AppRoutes.support),
                        ),
                        if (locked)
                          _Link('Đổi số điện thoại', onPressed: changePhone),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Numpad(
              enabled: !busy && !state.flashing && canType,
              onDigit: controller.addDigit,
              onBackspace: controller.backspace,
              onAction: () => unawaited(controller.submit()),
              actionIcon: Icons.check,
              actionLabel: 'Xác nhận mã',
              actionEnabled:
                  (state.code.length == OtpBoxes.length ||
                      state.challenge.isFirebaseAutomatic) &&
                  online &&
                  canType,
              actionLoading: state.isVerifying,
            ),
          ],
        ),
      ),
    );
  }
}

/// Đếm ngược "Gửi lại sau mm:ss" → khi tới giờ hiện hai thẻ chọn cách nhận
/// mã: SMS (chính) và gọi điện đọc mã (phụ, chỉ khi bật cờ).
class _ResendArea extends StatelessWidget {
  const _ResendArea({
    required this.state,
    required this.online,
    required this.busy,
    required this.voice,
    required this.nowUtc,
    required this.onResend,
    required this.onPaste,
  });

  final OtpState state;
  final bool online;
  final bool busy;
  final bool voice;
  final DateTime Function() nowUtc;
  final void Function(OtpChannel channel) onResend;
  final VoidCallback? onPaste;

  @override
  Widget build(BuildContext context) => CountdownBuilder(
    until: state.challenge.resendAt,
    nowUtc: nowUtc,
    builder: (_, remaining) {
      if (remaining > Duration.zero) {
        return Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            CountdownChip(remaining: remaining),
            _Link('Dán mã', onPressed: onPaste),
          ],
        );
      }
      final can = online && !busy;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OtpResendCard(
            label: 'Gửi lại qua tin nhắn SMS',
            icon: Icons.sms_outlined,
            onTap: can ? () => onResend(OtpChannel.sms) : null,
          ),
          if (voice) ...[
            const SizedBox(height: 8),
            OtpResendCard(
              label: 'Gọi điện đọc mã',
              icon: Icons.phone_in_talk_outlined,
              primary: false,
              onTap: can ? () => onResend(OtpChannel.voice) : null,
            ),
          ],
        ],
      );
    },
  );
}

/// Mã đã đúng nhưng tạo tài khoản lỗi: chỉ "Thử lại" (không nhập lại mã).
/// Số đã có tài khoản thì thay bằng nút "Đăng nhập".
class _RegisterFailedBlock extends StatelessWidget {
  const _RegisterFailedBlock({
    required this.failure,
    required this.nowUtc,
    required this.onLogin,
  });

  final AuthFailure? failure;
  final DateTime Function() nowUtc;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final exists = failure is PhoneExists;
    final expired = failure is SessionExpired;
    final text = exists
        ? 'Số này đã có tài khoản'
        : expired
        ? 'Phiên xác nhận đã hết. Bạn bấm Đổi số rồi nhận mã mới nhé.'
        : authFailureText(failure ?? const Unknown(), nowUtc: nowUtc());
    return Column(
      key: const ValueKey('register-failed'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            text,
            style: AppTypography.bodyMedium.copyWith(
              fontSize: 14,
              color: AppColors.error,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (exists) _Link('Đăng nhập', onPressed: onLogin),
      ],
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, {required this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = onPressed == null ? AppColors.faint : AppColors.primaryHover;
    final text = Text(
      label,
      style: AppTypography.labelLarge.copyWith(color: color),
    );
    final style = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: AppColors.primaryHover,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return icon == null
        ? TextButton(onPressed: onPressed, style: style, child: text)
        : TextButton.icon(
            onPressed: onPressed,
            icon: Icon(icon, color: color),
            label: text,
            style: style,
          );
  }
}
