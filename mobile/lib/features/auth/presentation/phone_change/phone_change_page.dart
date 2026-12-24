import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/entities/pin_policy.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/phone_change/phone_change_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_mask.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/flow_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/numpad.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_boxes.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/otp_error_widgets.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/register_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-10f · Đổi số điện thoại. Cần đã đăng nhập.
///
/// Bước 1 "Xác minh số cũ" đã xong (phiên đăng nhập + PIN ở bước sau), nên
/// màn mở thẳng bước 2 "Nhập số mới" rồi bước 3 "Xác nhận mã".
class PhoneChangePage extends ConsumerStatefulWidget {
  const PhoneChangePage({super.key});

  static const String offlineText = 'Cần có mạng để đổi số điện thoại';
  static const String successText = 'Đã đổi số điện thoại';
  /// Chỉ hiện các bước người dùng thấy trên màn này. Bước 1 "Xác minh số
  /// cũ" đã xong ngầm nhờ phiên đăng nhập, không đếm vào thanh tiến trình.
  static const List<String> stepLabels = ['Nhập số mới', 'Xác nhận mã'];

  @override
  ConsumerState<PhoneChangePage> createState() => _PhoneChangePageState();
}

class _PhoneChangePageState extends ConsumerState<PhoneChangePage> {
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _confirm = TextEditingController();
  final TextEditingController _pin = TextEditingController();
  final FocusNode _phoneFocus = FocusNode();
  final FocusNode _confirmFocus = FocusNode();
  final FocusNode _pinFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _phoneFocus.addListener(() {
      if (!_phoneFocus.hasFocus && _phone.text.isNotEmpty) {
        ref.read(phoneChangeControllerProvider.notifier).touchPhone();
      }
    });
    _confirmFocus.addListener(() {
      if (!_confirmFocus.hasFocus && _confirm.text.isNotEmpty) {
        ref.read(phoneChangeControllerProvider.notifier).touchConfirm();
      }
    });
  }

  @override
  void dispose() {
    // PIN không được nằm lại trong bộ nhớ ô nhập.
    _pin.clear();
    _pin.dispose();
    _phone.dispose();
    _confirm.dispose();
    _phoneFocus.dispose();
    _confirmFocus.dispose();
    _pinFocus.dispose();
    super.dispose();
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.settings);
    }
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    unawaited(ref.read(phoneChangeControllerProvider.notifier).submitForm());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(phoneChangeControllerProvider.select((s) => s.done), (_, done) {
      if (!done) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(PhoneChangePage.successText),
            backgroundColor: AppColors.success,
          ),
        );
      context.go(AppRoutes.settings);
    });
    // Gửi xong hoặc sai PIN: ô PIN luôn được xóa.
    ref.listen(phoneChangeControllerProvider.select((s) => s.currentPin), (
      _,
      pin,
    ) {
      if (pin.isEmpty && _pin.text.isNotEmpty) _pin.clear();
    });
    // Quay về form (gửi lại mã, số bị chiếm): giữ số mới người dùng đã gõ.
    final s = ref.watch(phoneChangeControllerProvider);
    final c = ref.read(phoneChangeControllerProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;
    final otp = s.step == PhoneChangeStep.otp;

    return PopScope(
      canPop: !otp,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) c.backToForm();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            children: [
              if (!online)
                const OfflineBanner(text: PhoneChangePage.offlineText),
              RegisterStepHeader(
                step: otp ? 2 : 1,
                labels: PhoneChangePage.stepLabels,
                onBack: s.busy ? () {} : (otp ? c.backToForm : _leave),
              ),
              Expanded(
                child: otp
                    ? _OtpStep(
                        state: s,
                        controller: c,
                        online: online,
                        nowUtc: nowUtc,
                      )
                    : _FormStep(
                        state: s,
                        controller: c,
                        online: online,
                        nowUtc: nowUtc,
                        phone: _phone,
                        confirm: _confirm,
                        pin: _pin,
                        phoneFocus: _phoneFocus,
                        confirmFocus: _confirmFocus,
                        pinFocus: _pinFocus,
                        onSubmit: _submit,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Bước 2: nhập số mới + PIN hiện tại ───────────────────────────────────────

class _FormStep extends StatelessWidget {
  const _FormStep({
    required this.state,
    required this.controller,
    required this.online,
    required this.nowUtc,
    required this.phone,
    required this.confirm,
    required this.pin,
    required this.phoneFocus,
    required this.confirmFocus,
    required this.pinFocus,
    required this.onSubmit,
  });

  final PhoneChangeState state;
  final PhoneChangeController controller;
  final bool online;
  final DateTime Function() nowUtc;
  final TextEditingController phone;
  final TextEditingController confirm;
  final TextEditingController pin;
  final FocusNode phoneFocus;
  final FocusNode confirmFocus;
  final FocusNode pinFocus;
  final VoidCallback onSubmit;

  static final List<TextInputFormatter> _phoneFormatters = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s.]')),
    LengthLimitingTextInputFormatter(16),
  ];

  @override
  Widget build(BuildContext context) {
    final failure = state.failure;
    final locked = failure is PinLocked ? failure : null;
    final canSubmit = state.isValid && online && !state.pinLocked;
    // Lỗi không thuộc ô nào (mất mạng, quá nhanh…) hiện ngay trên nút.
    final general =
        failure != null &&
            failure is! PinInvalid &&
            failure is! PinLocked &&
            failure is! PhoneExists
        ? failure
        : null;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Đổi số điện thoại',
                  style: AppTypography.headlineSmall.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 16),
                VerifiedPhoneCard(
                  maskedPhone: PhoneMask.mask(state.currentPhone),
                ),
                const SizedBox(height: 12),
                const WarningBox(
                  text:
                      'Sau khi đổi, bạn đăng nhập bằng số mới. '
                      'Thiết bị khác sẽ bị đăng xuất',
                ),
                const SizedBox(height: 20),
                LabeledField(
                  fieldKey: const ValueKey('field-new-phone'),
                  label: 'Số điện thoại mới *',
                  controller: phone,
                  focusNode: phoneFocus,
                  keyboardType: TextInputType.phone,
                  inputFormatters: _phoneFormatters,
                  errorText: state.newPhoneError,
                  onChanged: controller.setNewPhone,
                ),
                LabeledField(
                  fieldKey: const ValueKey('field-new-phone-confirm'),
                  label: 'Nhập lại số mới *',
                  controller: confirm,
                  focusNode: confirmFocus,
                  keyboardType: TextInputType.phone,
                  inputFormatters: _phoneFormatters,
                  errorText: state.confirmError,
                  onChanged: controller.setNewPhoneConfirm,
                ),
                LabeledField(
                  fieldKey: const ValueKey('field-current-pin'),
                  label: 'Mã PIN hiện tại *',
                  controller: pin,
                  focusNode: pinFocus,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(PinPolicy.length),
                  ],
                  errorText: state.pinError,
                  onChanged: controller.setCurrentPin,
                ),
                if (locked != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PinLockedBlock(
                      retryAt: locked.retryAt,
                      nowUtc: nowUtc,
                      onElapsed: controller.unlockElapsed,
                    ),
                  ),
                const DangerNote(text: 'Không thể hoàn tác sau khi xác nhận'),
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
              if (general != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FlowErrorLine(
                    '${authFailureText(general, nowUtc: nowUtc())} '
                    'Bấm Gửi mã đến số mới để thử lại.',
                  ),
                ),
              RegisterCta(
                label: 'Gửi mã đến số mới',
                loading: state.busy,
                onPressed: canSubmit ? onSubmit : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── Bước 3: nhập mã gửi tới số mới ───────────────────────────────────────────

class _OtpStep extends StatelessWidget {
  const _OtpStep({
    required this.state,
    required this.controller,
    required this.online,
    required this.nowUtc,
  });

  final PhoneChangeState state;
  final PhoneChangeController controller;
  final bool online;
  final DateTime Function() nowUtc;

  @override
  Widget build(BuildContext context) {
    final failure = state.failure;
    final locked = state.codeLocked;
    final expired = state.codeExpired;
    final canType = !locked && !expired;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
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
                Text(
                  'Đã gửi tới số mới ${state.newPhoneMasked}',
                  key: const ValueKey('otp-sent-to'),
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 20),
                Center(
                  child: OtpBoxes(
                    code: state.code,
                    dimmed: state.busy || locked,
                    hasError: state.flashing,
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
                    // Cần PIN để xin mã mới: quay về form.
                    onResend: controller.backToForm,
                  )
                else if (failure != null)
                  FlowErrorLine(
                    '${authFailureText(failure, nowUtc: nowUtc())} '
                    'Bấm ✓ để thử lại.',
                  ),
                const SizedBox(height: 8),
                FlowLink(
                  'Đổi số khác',
                  onPressed: state.busy ? null : controller.backToForm,
                ),
              ],
            ),
          ),
        ),
        Numpad(
          enabled: !state.busy && !state.flashing && canType,
          onDigit: controller.addDigit,
          onBackspace: controller.backspace,
          onAction: () => unawaited(controller.submitCode()),
          actionIcon: Icons.check,
          actionLabel: 'Xác nhận đổi số',
          actionEnabled:
              state.code.length == OtpBoxes.length && online && canType,
          actionLoading: state.busy,
        ),
      ],
    );
  }
}
