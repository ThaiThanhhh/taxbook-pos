import 'dart:async';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/widgets/double_back_exit.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_info_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/register_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bước cuối luồng đăng ký: chỉ nhập "Tên chủ hộ" (bắt buộc).
/// Xong → tạo tài khoản → màn "Bắt đầu thiết lập".
class RegisterInfoPage extends ConsumerStatefulWidget {
  const RegisterInfoPage({super.key});

  static const String offlineText = 'Cần có mạng để tạo tài khoản';
  static const String title = 'Thông tin chủ hộ';
  static const String fieldLabel = 'Tên chủ hộ';

  @override
  ConsumerState<RegisterInfoPage> createState() => _RegisterInfoPageState();
}

class _RegisterInfoPageState extends ConsumerState<RegisterInfoPage> {
  late final TextEditingController _name;
  final FocusNode _nameFocus = FocusNode();
  bool _nameTouched = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: ref.read(registerInfoControllerProvider).fullName,
    );
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && _name.text.isNotEmpty) {
        setState(() => _nameTouched = true);
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(registerInfoControllerProvider);
    final controller = ref.read(registerInfoControllerProvider.notifier);
    final nowUtc = ref.read(clockProvider).nowUtc;

    final nameError = _nameTouched ? s.nameError : null;
    final online = ref.watch(loginOnlineProvider);
    // Không thêm `online` vào canSubmit: connectivity_plus khởi tạo với
    // isOnline=false rồi mới resolve; khóa nút câm trong lúc đó là sai.
    final canSubmit = s.isValid && !s.busy;

    return DoubleBackExit(
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Column(
            children: [
              if (!online)
                const OfflineBanner(text: RegisterInfoPage.offlineText),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          RegisterInfoPage.title,
                          style: AppTypography.headlineSmall.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Cho chúng tôi biết tên bạn để bắt đầu',
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 20),
                      LabeledField(
                        fieldKey: const ValueKey('field-fullname'),
                        label: '${RegisterInfoPage.fieldLabel} *',
                        controller: _name,
                        focusNode: _nameFocus,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [LengthLimitingTextInputFormatter(60)],
                        errorText: nameError,
                        onChanged: controller.setFullName,
                      ),
                      if (s.failure != null) ...[
                        const SizedBox(height: 8),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            authFailureText(s.failure!, nowUtc: nowUtc()),
                            style: AppTypography.bodyMedium.copyWith(
                              fontSize: 13,
                              color: AppColors.error,
                            ),
                          ),
                        ),
                      ],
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
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    key: const ValueKey('register-info-submit'),
                    onPressed: canSubmit
                        ? () => unawaited(controller.submit())
                        : null,
                    style: FilledButton.styleFrom(
                      shape: const RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
                    ),
                    child: s.busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.onPrimary,
                            ),
                          )
                        : const Text('Tiếp tục'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
