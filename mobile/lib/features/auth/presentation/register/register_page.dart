import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/domain/failures/auth_failure.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/utils/phone_validator.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/countdown_chip.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/register_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// M-10d · Đăng ký mới, bước 1/2 (Thông tin). Bước 2/2 là `OtpPage` (cùng
/// bàn phím nhập mã), có thêm thanh bước. Một hành động chính: "Tiếp tục".
///
/// Nội dung form nằm trong `registerFormProvider` (không autoDispose) nên
/// xoay màn hình hay bấm ← từ bước 2 đều giữ nguyên.
class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({this.prefillPhone, super.key});

  static const String offlineText = 'Cần có mạng để nhận mã xác nhận';

  /// Số đã gõ ở M-10a, điền sẵn nếu form chưa có số.
  final String? prefillPhone;

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _tax;
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _phoneFocus = FocusNode();
  final FocusNode _taxFocus = FocusNode();
  bool _nameTouched = false;
  bool _phoneTouched = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(registerFormProvider);
    // Điền sẵn vào ô ngay (không nháy); provider chỉ được sửa sau khi dựng
    // xong khung đầu tiên (Riverpod cấm sửa trong vòng đời widget).
    final prefill = widget.prefillPhone;
    final usePrefill = s.phone.isEmpty && prefill != null && prefill.isNotEmpty;
    _name = TextEditingController(text: s.fullName);
    _phone = TextEditingController(text: usePrefill ? prefill : s.phone);
    _tax = TextEditingController(text: s.taxCode);
    if (usePrefill) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(registerFormProvider.notifier).prefillPhone(prefill);
        }
      });
    }
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && _name.text.isNotEmpty) {
        setState(() => _nameTouched = true);
      }
    });
    _phoneFocus.addListener(() {
      if (!_phoneFocus.hasFocus && _phone.text.isNotEmpty) {
        setState(() => _phoneTouched = true);
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _tax.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    _taxFocus.dispose();
    super.dispose();
  }

  // Chưa rời ô thì chưa báo lỗi tên (đang gõ dở).
  String? _nameError(RegisterFormState s) => _nameTouched ? s.nameError : null;

  String? _phoneError(RegisterFormState s) {
    if (s.phoneExists) return 'Số này đã có tài khoản';
    if (s.phone.isEmpty) return _phoneTouched ? s.phoneError : null;
    // Gõ sai đầu số thì báo sớm (như M-10a); còn lại báo khi rời ô.
    final raw = s.phone.replaceAll(RegExp(r'[\s.]'), '');
    final early = !raw.startsWith('+') && PhoneValidator.hasFormatError(raw);
    return (_phoneTouched || early) ? s.phoneError : null;
  }

  void _submit() {
    final controller = ref.read(registerFormProvider.notifier);
    FocusScope.of(context).unfocus();
    // Quay lại từ bước 2 mà không sửa gì: dùng lại mã đã gửi, không xin mã mới.
    if (controller.hasReusableChallenge()) {
      unawaited(context.push(AppRoutes.loginOtp));
      return;
    }
    unawaited(controller.submit());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(registerFormProvider.select((s) => s.status), (_, status) {
      if (status is LoginCodeSent) unawaited(context.push(AppRoutes.loginOtp));
    });

    final s = ref.watch(registerFormProvider);
    final controller = ref.read(registerFormProvider.notifier);
    final online = ref.watch(loginOnlineProvider);
    final nowUtc = ref.read(clockProvider).nowUtc;

    final failure = s.failure;
    final rateLimited = s.retryAt != null && failure is RateLimited;
    final canSubmit = s.isValid && online && !rateLimited;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            if (!online) const OfflineBanner(text: RegisterPage.offlineText),
            RegisterStepHeader(
              step: 1,
              onBack: () => context.go(AppRoutes.login),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Đăng ký tài khoản',
                      style: AppTypography.headlineSmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 20),
                    LabeledField(
                      fieldKey: const ValueKey('field-name'),
                      label: 'Họ và tên chủ hộ *',
                      controller: _name,
                      focusNode: _nameFocus,
                      textCapitalization: TextCapitalization.words,
                      inputFormatters: [LengthLimitingTextInputFormatter(60)],
                      errorText: _nameError(s),
                      onChanged: controller.setName,
                    ),
                    // Dòng lỗi của mỗi ô đã có chỗ dành sẵn (28) nên không
                    // cần thêm khoảng cách giữa các ô.
                    LabeledField(
                      fieldKey: const ValueKey('field-phone'),
                      label: 'Số điện thoại *',
                      controller: _phone,
                      focusNode: _phoneFocus,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s.]')),
                        LengthLimitingTextInputFormatter(16),
                      ],
                      errorText: _phoneError(s),
                      errorAction: s.phoneExists
                          ? TextButton(
                              key: const ValueKey('phone-exists-login'),
                              onPressed: () => context.go(AppRoutes.login),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                foregroundColor: AppColors.primaryHover,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              child: Text(
                                'Đăng nhập',
                                style: AppTypography.labelLarge.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryHover,
                                ),
                              ),
                            )
                          : null,
                      onChanged: controller.setPhone,
                    ),
                    LabeledField(
                      fieldKey: const ValueKey('field-tax'),
                      label: 'Mã số thuế (không bắt buộc)',
                      controller: _tax,
                      focusNode: _taxFocus,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[0-9\-\s.]'),
                        ),
                        LengthLimitingTextInputFormatter(16),
                      ],
                      errorText: s.taxCode.isEmpty ? null : s.taxError,
                      onChanged: controller.setTaxCode,
                    ),
                    const SizedBox(height: 8),
                    const InfoBox(
                      text: 'Chưa có cũng được, bổ sung sau trong Tùy chỉnh',
                    ),
                    const SizedBox(height: 8),
                    TermsRow(
                      checked: s.accepted,
                      onChanged: controller.setAccepted,
                      onOpenTerms: () => context.push(AppRoutes.support),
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
                  if (failure != null && !s.phoneExists)
                    _FailureRow(
                      failure: failure,
                      retryAt: s.retryAt,
                      nowUtc: nowUtc,
                      onRetry: online ? _submit : null,
                      onElapsed: controller.rateLimitElapsed,
                    ),
                  RegisterCta(
                    label: 'Tiếp tục',
                    loading: s.isSending,
                    onPressed: canSubmit ? _submit : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lỗi gửi mã ở dưới form: câu báo + nút "Thử lại" (hoặc đếm ngược khi bị
/// giới hạn). Không dùng hộp thoại.
class _FailureRow extends StatelessWidget {
  const _FailureRow({
    required this.failure,
    required this.retryAt,
    required this.nowUtc,
    required this.onRetry,
    required this.onElapsed,
  });

  final AuthFailure failure;
  final DateTime? retryAt;
  final DateTime Function() nowUtc;
  final VoidCallback? onRetry;
  final VoidCallback onElapsed;

  @override
  Widget build(BuildContext context) {
    final until = retryAt;
    if (failure is RateLimited && until != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: CountdownBuilder(
          until: until,
          nowUtc: nowUtc,
          onDone: onElapsed,
          builder: (_, remaining) => Semantics(
            liveRegion: true,
            child: Text(
              'Bạn thử lại sau ${formatMmSs(remaining)}',
              key: const ValueKey('register-failure'),
              style: AppTypography.bodyMedium.copyWith(
                fontSize: 13,
                color: AppColors.error,
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                authFailureText(failure, nowUtc: nowUtc()),
                key: const ValueKey('register-failure'),
                style: AppTypography.bodyMedium.copyWith(
                  fontSize: 13,
                  color: AppColors.error,
                ),
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('register-retry'),
            onPressed: onRetry,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: AppColors.primaryHover,
            ),
            child: Text(
              'Thử lại',
              style: AppTypography.labelLarge.copyWith(
                fontWeight: FontWeight.w700,
                color: onRetry == null
                    ? AppColors.faint
                    : AppColors.primaryHover,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
