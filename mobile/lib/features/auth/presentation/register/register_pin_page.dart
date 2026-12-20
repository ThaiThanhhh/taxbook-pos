import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_pin_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/flow_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/register_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-04 · Đặt mã PIN khi đăng ký (bước 3/3, sau khi xác nhận mã).
/// Nhập PIN 6 số rồi nhập lại; khớp thì tạo tài khoản và vào thiết lập hộ.
class RegisterPinPage extends ConsumerWidget {
  const RegisterPinPage({super.key});

  static const String offlineText = 'Cần có mạng để tạo tài khoản';
  static const String weakText = 'PIN quá dễ đoán';
  static const String mismatchText = 'Hai lần nhập PIN chưa giống nhau';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(registerPinControllerProvider);
    final controller = ref.read(registerPinControllerProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;
    final failure = state.failure;
    final weak = state.pinWeak || failure is PinWeak;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            if (!online) const OfflineBanner(text: offlineText),
            RegisterStepHeader(
              step: 3,
              // Quay lại = nhận mã mới (mã cũ đã dùng); giữ form đã điền.
              onBack: state.busy ? () {} : () => context.go(AppRoutes.register),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Tạo mã PIN',
                        style: AppTypography.headlineSmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'PIN gồm 6 số, dùng để xác nhận các thao tác quan '
                      'trọng. Không dùng dãy số dễ đoán.',
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 20),
                    _label('Mã PIN'),
                    const SizedBox(height: 8),
                    Center(
                      child: OtpBoxes(
                        key: const ValueKey('reg-pin-boxes'),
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
                              child: FlowErrorLine(weakText),
                            )
                          : !state.confirming && state.overflow
                          ? const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: FlowErrorLine(PinPolicy.overflowMessage),
                            )
                          : null,
                    ),
                    const SizedBox(height: 8),
                    _label('Xác nhận mã PIN'),
                    const SizedBox(height: 8),
                    Center(
                      child: OtpBoxes(
                        key: const ValueKey('reg-pin-confirm-boxes'),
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
                              child: FlowErrorLine(PinPolicy.overflowMessage),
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
              onAction: () => unawaited(controller.submit()),
              actionIcon: Icons.check,
              actionLabel: 'Tạo tài khoản',
              actionEnabled: state.ready && online,
              actionLoading: state.busy,
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: AppTypography.bodyMedium.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.muted,
    ),
  );
}
