import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/auth/presentation/register/register_info_controller.dart';
import 'package:dt13_pos/features/auth/presentation/utils/auth_failure_text.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/offline_banner.dart';
import 'package:dt13_pos/features/auth/presentation/widgets/register_widgets.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Bước cuối luồng đăng ký: điền tên chủ hộ + tên quán + địa chỉ + ngành.
/// Trỏ route `/register/info`. Firebase chỉ nhập họ tên và điều khoản.
class RegisterInfoPage extends ConsumerStatefulWidget {
  const RegisterInfoPage({super.key});

  static const String offlineText = 'Cần có mạng để tạo tài khoản';

  @override
  ConsumerState<RegisterInfoPage> createState() => _RegisterInfoPageState();
}

class _RegisterInfoPageState extends ConsumerState<RegisterInfoPage> {
  late final TextEditingController _name;
  late final TextEditingController _shop;
  late final TextEditingController _address;
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _shopFocus = FocusNode();
  final FocusNode _addressFocus = FocusNode();
  bool _nameTouched = false;
  bool _shopTouched = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(registerInfoControllerProvider);
    _name = TextEditingController(text: s.fullName);
    _shop = TextEditingController(text: s.shopName);
    _address = TextEditingController(text: s.address);

    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && _name.text.isNotEmpty) {
        setState(() => _nameTouched = true);
      }
    });
    _shopFocus.addListener(() {
      if (!_shopFocus.hasFocus && _shop.text.isNotEmpty) {
        setState(() => _shopTouched = true);
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _shop.dispose();
    _address.dispose();
    _nameFocus.dispose();
    _shopFocus.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(registerInfoControllerProvider);
    final controller = ref.read(registerInfoControllerProvider.notifier);
    final nowUtc = ref.read(clockProvider).nowUtc;

    final nameError = _nameTouched ? s.nameError : null;
    final shopError = _shopTouched ? s.shopNameError : null;
    final online = ref.watch(loginOnlineProvider);
    // Không thêm `online` vào canSubmit: connectivity_plus khởi tạo với
    // isOnline=false và chỉ resolve sau vài trăm ms. Nút sẽ bị khóa câm trong
    // cửa sổ đó mà không có phản hồi nào cho người dùng. Banner offline đủ
    // để cảnh báo; controller.submit() đã guard `loginOnlineProvider` trước
    // khi gọi API nên sẽ không gửi request khi thực sự mất mạng.
    final canSubmit = s.isValid && !s.busy;

    return Scaffold(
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
                        s.requiresShopInfo
                            ? 'Thông tin quán'
                            : 'Thông tin chủ hộ',
                        style: AppTypography.headlineSmall.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      s.requiresShopInfo
                          ? 'Điền thêm vài thông tin để bắt đầu bán hàng'
                          : 'Nhập họ tên để tạo tài khoản. Thông tin quán sẽ được khai báo sau.',
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 20),
                    LabeledField(
                      fieldKey: const ValueKey('field-fullname'),
                      label: 'Họ và tên chủ hộ *',
                      controller: _name,
                      focusNode: _nameFocus,
                      textCapitalization: TextCapitalization.words,
                      inputFormatters: [LengthLimitingTextInputFormatter(60)],
                      errorText: nameError,
                      onChanged: controller.setFullName,
                    ),
                    if (s.requiresShopInfo) ...[
                      LabeledField(
                        fieldKey: const ValueKey('field-shopname'),
                        label: 'Tên quán *',
                        controller: _shop,
                        focusNode: _shopFocus,
                        textCapitalization: TextCapitalization.sentences,
                        inputFormatters: [LengthLimitingTextInputFormatter(60)],
                        errorText: shopError,
                        onChanged: controller.setShopName,
                      ),
                      LabeledField(
                        fieldKey: const ValueKey('field-address'),
                        label: 'Địa chỉ (không bắt buộc)',
                        controller: _address,
                        focusNode: _addressFocus,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        inputFormatters: [
                          LengthLimitingTextInputFormatter(120),
                        ],
                        onChanged: controller.setAddress,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Ngành hàng',
                        style: AppTypography.bodyMedium.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _IndustryPicker(
                        selected: s.industry,
                        onChanged: controller.setIndustry,
                      ),
                      const SizedBox(height: 16),
                    ],
                    TermsRow(
                      checked: s.accepted,
                      onChanged: controller.setAccepted,
                      onOpenTerms: () => context.push(AppRoutes.support),
                    ),
                    if (s.restartRequired) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: s.busy
                            ? null
                            : () {
                                controller.restartFirebase();
                                context.go(AppRoutes.authRegister);
                              },
                        child: const Text('Quay lại đăng ký'),
                      ),
                    ],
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
                      : const Text('Bắt đầu bán hàng'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chọn ngành hàng: danh sách 5 tile, chọn 1.
class _IndustryPicker extends StatelessWidget {
  const _IndustryPicker({required this.selected, required this.onChanged});

  final Industry selected;
  final ValueChanged<Industry> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final industry in Industry.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            key: ValueKey('industry-${industry.code}'),
            onTap: () => onChanged(industry),
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: industry == selected
                    ? AppColors.primarySoft
                    : AppColors.surface,
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                border: Border.all(
                  color: industry == selected
                      ? AppColors.primary
                      : AppColors.line,
                  width: industry == selected ? 2 : 1.5,
                ),
              ),
              child: Row(
                children: [
                  Text(industry.emoji, style: const TextStyle(fontSize: 24)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          industry.label,
                          style: AppTypography.bodyMedium.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        Text(
                          industry.taxSummary,
                          style: AppTypography.bodyMedium.copyWith(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (industry == selected)
                    const Icon(
                      Icons.check_circle,
                      color: AppColors.primary,
                      size: 22,
                    ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}
