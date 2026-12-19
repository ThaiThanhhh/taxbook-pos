import 'dart:async';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/settings/pin_change_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/flow_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Tùy chỉnh → Đổi mã PIN. Ba bước trên một màn: PIN hiện tại → PIN mới →
/// nhập lại. Cần phiên đang đăng nhập; không cần mã SMS.
class PinChangePage extends ConsumerWidget {
  const PinChangePage({super.key});

  static const String offlineText = 'Cần có mạng để đổi mã PIN';
  static const String successText = 'Đã đổi mã PIN';
  static const String weakText = 'PIN quá dễ đoán';
  static const String sameText = 'PIN mới phải khác PIN hiện tại';
  static const String mismatchText = 'Hai lần nhập PIN chưa giống nhau';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(pinChangeControllerProvider.select((s) => s.done), (_, done) {
      if (!done) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(successText)));
      context.pop();
    });

    final state = ref.watch(pinChangeControllerProvider);
    final controller = ref.read(pinChangeControllerProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;
    final failure = state.failure;

    final (title, hint) = switch (state.stage) {
      PinChangeStage.current => (
        'Nhập PIN hiện tại',
        'Nhập mã PIN bạn đang dùng để xác nhận.',
      ),
      PinChangeStage.fresh => (
        'Nhập PIN mới',
        'PIN gồm 6 số. Không dùng dãy số dễ đoán.',
      ),
      PinChangeStage.confirm => (
        'Nhập lại PIN mới',
        'Nhập lại đúng PIN mới vừa đặt.',
      ),
    };
    final stepNo = state.stage.index + 1;

    final String? inline = switch (state.stage) {
      PinChangeStage.fresh when state.freshWeak => PinChangePage.weakText,
      PinChangeStage.fresh when state.sameAsCurrent => PinChangePage.sameText,
      PinChangeStage.confirm when state.mismatch => PinChangePage.mismatchText,
      _ => null,
    };

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('Đổi mã PIN'),
        leading: IconButton(
          key: const ValueKey('pin-change-back'),
          tooltip: 'Quay lại',
          icon: const Icon(Icons.arrow_back),
          onPressed: state.busy ? null : () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!online) const OfflineBanner(text: PinChangePage.offlineText),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Bước $stepNo/3',
                      key: const ValueKey('pin-change-step'),
                      style: AppTypography.bodyMedium.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: AppTypography.headlineSmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      hint,
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Center(
                      child: OtpBoxes(
                        key: const ValueKey('pin-change-boxes'),
                        code: state.active,
                        obscure: true,
                        noun: title,
                        blinkCursor: false,
                        dimmed: state.busy,
                        hasError: inline != null,
                        errorVersion: inline != null ? 1 : 0,
                      ),
                    ),
                    SizedBox(
                      height: 28,
                      child: inline != null
                          ? Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: FlowErrorLine(inline),
                            )
                          : null,
                    ),
                    if (failure != null)
                      FlowErrorLine(
                        failure is PinWeak
                            ? 'PIN quá dễ đoán. Bạn chọn dãy số khác nhé.'
                            : authFailureText(failure, nowUtc: nowUtc()),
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
              actionLabel: 'Đổi mã PIN',
              actionEnabled:
                  state.stage == PinChangeStage.confirm &&
                  state.confirm.length == OtpBoxes.length &&
                  !state.mismatch &&
                  online,
              actionLoading: state.busy,
            ),
          ],
        ),
      ),
    );
  }
}
