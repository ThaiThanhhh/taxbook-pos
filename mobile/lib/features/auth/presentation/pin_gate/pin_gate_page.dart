import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/pin_gate/pin_gate_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_mask.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/flow_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Màn PIN thiết bị — hai chế độ:
///
/// **Verify** (mở app hằng ngày): "Chào chủ quán · Nhập mã PIN để vào".
/// Sai 5 lần → khóa 15 phút; link "Quên mã PIN" xuất hiện khi khóa.
///
/// **Create** (máy mới hoặc chưa đặt PIN): "Đặt mã PIN" + xác nhận.
class PinGatePage extends ConsumerWidget {
  const PinGatePage({required this.phone, super.key});

  final String phone;

  static const String offlineVerifyText =
      'Đang offline — vẫn bán được sau khi nhập PIN';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pinGateControllerProvider(phone);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;

    final isVerify = state.mode == PinGateMode.verify;
    final isLocked = state.gate.isLocked(nowUtc());

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            if (!online && isVerify)
              const OfflineBanner(text: offlineVerifyText),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 32, 16, 8),
                child: isVerify
                    ? _VerifyBody(
                        phone: phone,
                        state: state,
                        nowUtc: nowUtc,
                        onLockExpired: controller.lockExpired,
                        onForgotPin: () =>
                            context.go(AppRoutes.pinForgot, extra: phone),
                      )
                    : _CreateBody(state: state, controller: controller),
              ),
            ),
            Numpad(
              enabled: !state.busy && !isLocked,
              onDigit: controller.addDigit,
              onBackspace: controller.backspace,
              onAction: () => unawaited(controller.submit()),
              actionIcon: Icons.check,
              actionLabel: isVerify ? 'Vào bán hàng' : 'Xác nhận PIN',
              actionEnabled: isVerify
                  ? state.verifyReady && !isLocked
                  : state.createReady,
              actionLoading: state.busy,
            ),
          ],
        ),
      ),
    );
  }
}

// ── Chế độ xác nhận PIN hằng ngày ────────────────────────────────────────────

class _VerifyBody extends StatelessWidget {
  const _VerifyBody({
    required this.phone,
    required this.state,
    required this.nowUtc,
    required this.onLockExpired,
    required this.onForgotPin,
  });

  final String phone;
  final PinGateState state;
  final DateTime Function() nowUtc;
  final VoidCallback onLockExpired;
  final VoidCallback onForgotPin;

  @override
  Widget build(BuildContext context) {
    final locked = state.gate.isLocked(nowUtc());
    final failure = state.failure;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Chào chủ quán 👋',
          style: AppTypography.headlineLarge.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          PhoneMask.mask(phone),
          style: AppTypography.bodyLarge.copyWith(color: AppColors.muted),
        ),
        const SizedBox(height: 32),
        Text(
          'Nhập mã PIN để vào',
          style: AppTypography.titleSmall.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: OtpBoxes(
            key: const ValueKey('pin-gate-boxes'),
            code: state.pin,
            obscure: true,
            noun: 'Mã PIN thiết bị',
            blinkCursor: !locked,
            dimmed: state.busy || locked,
            hasError: state.flashing || locked || state.overflow,
            focused: !locked && !state.busy,
            errorVersion: state.errorVersion,
          ),
        ),
        const SizedBox(height: 12),
        if (locked && failure is PinLocked)
          PinLockedBlock(
            retryAt: failure.retryAt,
            nowUtc: nowUtc,
            onElapsed: onLockExpired,
          )
        else if (state.overflow)
          const FlowErrorLine(PinPolicy.overflowMessage)
        else if (state.gate.wrong > 0 && !locked)
          FlowErrorLine(
            'Mã PIN chưa đúng. Còn ${state.gate.attemptsLeft} lần thử.',
          )
        else if (failure != null && failure is! PinLocked)
          FlowErrorLine(authFailureText(failure, nowUtc: nowUtc())),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerRight,
          child: FlowLink('Quên mã PIN?', onPressed: onForgotPin),
        ),
      ],
    );
  }
}

// ── Chế độ đặt PIN mới (máy mới) ─────────────────────────────────────────────

class _CreateBody extends StatelessWidget {
  const _CreateBody({required this.state, required this.controller});

  final PinGateState state;
  final PinGateController controller;

  @override
  Widget build(BuildContext context) {
    final weak = state.pinWeak;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Đặt mã PIN thiết bị',
          style: AppTypography.headlineSmall.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'PIN gồm 6 số, dùng để mở app mỗi ngày. '
          'Không dùng dãy số dễ đoán.',
          style: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
        ),
        const SizedBox(height: 24),
        const _PinLabel('Mã PIN'),
        const SizedBox(height: 8),
        Center(
          child: OtpBoxes(
            key: const ValueKey('pin-create-boxes'),
            code: state.pin,
            obscure: true,
            noun: 'Mã PIN',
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
                  child: FlowErrorLine('PIN quá dễ đoán'),
                )
              : !state.confirming && state.overflow
              ? const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: FlowErrorLine(PinPolicy.overflowMessage),
                )
              : null,
        ),
        const _PinLabel('Nhập lại mã PIN'),
        const SizedBox(height: 8),
        Center(
          child: OtpBoxes(
            key: const ValueKey('pin-create-confirm-boxes'),
            code: state.pinConfirm,
            obscure: true,
            noun: 'Nhập lại mã PIN',
            blinkCursor: false,
            dimmed: state.busy,
            hasError: state.pinMismatch || (state.confirming && state.overflow),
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
                  child: FlowErrorLine(PinPolicy.overflowMessage),
                )
              : state.pinMismatch
              ? const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: FlowErrorLine('Hai lần nhập PIN chưa giống nhau'),
                )
              : null,
        ),
      ],
    );
  }
}

class _PinLabel extends StatelessWidget {
  const _PinLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTypography.bodyMedium.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.muted,
    ),
  );
}
