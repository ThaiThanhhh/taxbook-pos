import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/forgot_pin/forgot_pin_controller.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/countdown_chip.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/flow_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_error_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/register_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-10e · Quên mã PIN. Một route, ba bước:
/// giới thiệu + gửi mã → nhập mã → đặt PIN mới (nhập 2 lần).
/// Mỗi bước chỉ có một hành động chính.
class ForgotPinPage extends ConsumerWidget {
  const ForgotPinPage({required this.phone, super.key});

  /// Số đăng nhập cần đặt lại PIN (đã chuẩn hóa).
  final String phone;

  static const String offlineText = 'Cần có mạng để đặt lại mã PIN';
  static const String successText = 'Đã đặt lại mã PIN';
  static const List<String> timeline = [
    'Nhận mã SMS',
    'Nhập mã',
    'Đặt PIN mới',
  ];

  void _leave(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.authLogin);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = forgotPinControllerProvider(phone);
    ref.listen(provider.select((s) => s.done), (_, done) {
      if (!done) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(successText),
            backgroundColor: AppColors.success,
          ),
        );
      context.go(AppRoutes.authLogin);
    });

    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;

    void back() {
      if (!controller.back()) _leave(context);
    }

    return PopScope(
      canPop: state.step == ForgotPinStep.info,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) controller.back();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            children: [
              if (!online) const OfflineBanner(text: offlineText),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
                  child: IconButton(
                    key: const ValueKey('forgot-back'),
                    tooltip: 'Quay lại',
                    onPressed: state.busy ? null : back,
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    icon: const Icon(Icons.arrow_back, color: AppColors.ink),
                  ),
                ),
              ),
              Expanded(
                child: switch (state.step) {
                  ForgotPinStep.info => _InfoStep(
                    state: state,
                    online: online,
                    nowUtc: nowUtc,
                    onSend: () => unawaited(controller.sendCode()),
                  ),
                  ForgotPinStep.otp => _OtpStep(
                    state: state,
                    online: online,
                    nowUtc: nowUtc,
                    controller: controller,
                  ),
                  ForgotPinStep.pin => _PinStep(
                    state: state,
                    online: online,
                    nowUtc: nowUtc,
                    controller: controller,
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _title(String text) => Semantics(
  header: true,
  child: Text(
    text,
    style: AppTypography.headlineSmall.copyWith(
      fontWeight: FontWeight.w700,
      color: AppColors.ink,
    ),
  ),
);

Widget _subtitle(String text) => Text(
  text,
  style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
);

// ── Bước 1: giới thiệu + gửi mã ─────────────────────────────────────────────

class _InfoStep extends StatelessWidget {
  const _InfoStep({
    required this.state,
    required this.online,
    required this.nowUtc,
    required this.onSend,
  });

  final ForgotPinState state;
  final bool online;
  final DateTime Function() nowUtc;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final failure = state.failure;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(child: LockIllustration()),
                const SizedBox(height: 24),
                _title('Quên mã PIN?'),
                const SizedBox(height: 8),
                Text(
                  'Chúng tôi sẽ gửi mã xác nhận đến số '
                  '${state.phoneMasked} để bạn đặt lại PIN',
                  key: const ValueKey('forgot-desc'),
                  style: AppTypography.bodyLarge.copyWith(
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 24),
                const FlowTimeline(steps: ForgotPinPage.timeline, current: 0),
                const SizedBox(height: 8),
                // Người mất số không tự xác minh được: nhờ nhân viên hỗ trợ.
                FlowLink(
                  'Tôi không còn dùng số này',
                  onPressed: () => context.push(AppRoutes.support),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (failure != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FlowErrorLine(
                    '${authFailureText(failure, nowUtc: nowUtc())} '
                    'Bấm Gửi mã xác nhận để thử lại.',
                  ),
                ),
              RegisterCta(
                label: 'Gửi mã xác nhận',
                loading: state.busy,
                onPressed: online ? onSend : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Bước 2: nhập mã ──────────────────────────────────────────────────────────

class _OtpStep extends StatelessWidget {
  const _OtpStep({
    required this.state,
    required this.online,
    required this.nowUtc,
    required this.controller,
  });

  final ForgotPinState state;
  final bool online;
  final DateTime Function() nowUtc;
  final ForgotPinController controller;

  @override
  Widget build(BuildContext context) {
    final failure = state.failure;
    final locked = state.codeLocked;
    final expired = state.codeExpired;
    final canType = !locked && !expired;
    final resendAt = state.resendAt;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FlowTimeline(steps: ForgotPinPage.timeline, current: 1),
                const SizedBox(height: 20),
                _title('Nhập mã xác nhận'),
                const SizedBox(height: 8),
                _subtitle('Đã gửi tới ${state.phoneMasked}'),
                const SizedBox(height: 20),
                Center(
                  child: OtpBoxes(
                    code: state.code,
                    dimmed: state.busy || locked,
                    hasError: state.flashing || state.overflow,
                    focused: canType,
                    errorVersion: state.errorVersion,
                  ),
                ),
                const SizedBox(height: 12),
                if (locked && failure is OtpLocked)
                  OtpLockedBlock(
                    retryAt: failure.retryAt,
                    nowUtc: nowUtc,
                    onElapsed: controller.unlockElapsed,
                  )
                else if (failure is OtpInvalid)
                  OtpWrongBlock(attemptsLeft: failure.remaining)
                else if (expired)
                  OtpExpiredBlock(
                    busy: state.busy,
                    onResend: online
                        ? () => unawaited(controller.resend())
                        : null,
                  )
                else if (failure != null)
                  FlowErrorLine(authFailureText(failure, nowUtc: nowUtc())),
                const SizedBox(height: 8),
                if (canType && resendAt != null)
                  CountdownBuilder(
                    until: resendAt,
                    nowUtc: nowUtc,
                    builder: (_, remaining) => remaining > Duration.zero
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: CountdownChip(remaining: remaining),
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: FlowLink(
                              'Gửi lại mã',
                              onPressed: online && !state.busy
                                  ? () => unawaited(controller.resend())
                                  : null,
                            ),
                          ),
                  ),
              ],
            ),
          ),
        ),
        Numpad(
          enabled: !state.busy && !state.flashing && canType,
          onDigit: controller.addDigit,
          onBackspace: controller.backspace,
          onAction: controller.submitCode,
          actionIcon: Icons.arrow_forward,
          actionLabel: 'Tiếp tục đặt PIN mới',
          actionEnabled: state.code.length == OtpBoxes.length && canType,
        ),
      ],
    );
  }
}

// ── Bước 3: đặt PIN mới ──────────────────────────────────────────────────────

class _PinStep extends StatelessWidget {
  const _PinStep({
    required this.state,
    required this.online,
    required this.nowUtc,
    required this.controller,
  });

  final ForgotPinState state;
  final bool online;
  final DateTime Function() nowUtc;
  final ForgotPinController controller;

  static const String weakText = 'PIN quá dễ đoán';
  static const String mismatchText = 'Hai lần nhập PIN chưa giống nhau';

  @override
  Widget build(BuildContext context) {
    final weak = state.pinWeak || state.failure is PinWeak;
    final failure = state.failure;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const FlowTimeline(steps: ForgotPinPage.timeline, current: 2),
                const SizedBox(height: 20),
                _title('Đặt mã PIN mới'),
                const SizedBox(height: 8),
                _subtitle('PIN gồm 6 số. Không dùng dãy số dễ đoán.'),
                const SizedBox(height: 20),
                _boxLabel('PIN mới'),
                const SizedBox(height: 8),
                Center(
                  child: OtpBoxes(
                    key: const ValueKey('pin-boxes'),
                    code: state.pin,
                    obscure: true,
                    noun: 'Mã PIN mới',
                    blinkCursor: false,
                    dimmed: state.busy,
                    hasError: weak || (!state.confirming && state.overflow),
                    focused: !state.confirming,
                    errorVersion: weak ? 1 : 0,
                    onTap: controller.focusPin,
                  ),
                ),
                SizedBox(
                  height: 28,
                  child: weak
                      ? const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: FlowErrorLine(weakText),
                        )
                      : !state.confirming && state.overflow
                      ? const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: FlowErrorLine('Chỉ nhập 6 số'),
                        )
                      : null,
                ),
                const SizedBox(height: 8),
                _boxLabel('Nhập lại PIN'),
                const SizedBox(height: 8),
                Center(
                  child: OtpBoxes(
                    key: const ValueKey('pin-confirm-boxes'),
                    code: state.pinConfirm,
                    obscure: true,
                    noun: 'Mã PIN nhập lại',
                    blinkCursor: false,
                    dimmed: state.busy,
                    hasError:
                        state.pinMismatch ||
                        (state.confirming && state.overflow),
                    focused: state.confirming,
                    errorVersion: state.pinMismatch ? 1 : 0,
                    onTap: controller.focusConfirm,
                  ),
                ),
                SizedBox(
                  height: 28,
                  child: state.confirming && state.overflow
                      ? const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: FlowErrorLine('Chỉ nhập 6 số'),
                        )
                      : state.pinMismatch
                      ? const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: FlowErrorLine(mismatchText),
                        )
                      : null,
                ),
                if (failure != null && failure is! PinWeak)
                  FlowErrorLine(
                    '${authFailureText(failure, nowUtc: nowUtc())} '
                    'Bấm ✓ để thử lại.',
                  ),
              ],
            ),
          ),
        ),
        Numpad(
          enabled: !state.busy,
          onDigit: controller.addDigit,
          onBackspace: controller.backspace,
          onAction: () => unawaited(controller.submitPin()),
          actionIcon: Icons.check,
          actionLabel: 'Đặt PIN mới',
          actionEnabled: state.pinReady && online,
          actionLoading: state.busy,
        ),
      ],
    );
  }

  Widget _boxLabel(String text) => Text(
    text,
    style: AppTypography.bodyMedium.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.muted,
    ),
  );
}
