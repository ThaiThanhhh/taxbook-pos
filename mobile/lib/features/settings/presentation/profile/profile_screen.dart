import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/auth/presentation/utils/register_validators.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Tùy chỉnh → Thông tin cá nhân.
///
/// Các trường sửa được: tên chủ hộ, tên quán, địa chỉ, mã số thuế.
/// Số điện thoại chỉ đọc (đổi qua màn Bảo mật). Nút "Lưu" chỉ bật khi
/// có thay đổi hợp lệ. Lưu offline ngay, hiện snackbar thành công.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _ownerCtrl = TextEditingController();
  final _shopCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();

  bool _populated = false;
  bool _saving = false;

  @override
  void dispose() {
    _ownerCtrl.dispose();
    _shopCtrl.dispose();
    _addressCtrl.dispose();
    _taxCtrl.dispose();
    super.dispose();
  }

  void _populate(ShopProfile p) {
    if (_populated) return;
    _populated = true;
    _ownerCtrl.text = p.ownerName;
    _shopCtrl.text = p.shopName;
    _addressCtrl.text = p.address;
    _taxCtrl.text = p.taxCode;
  }

  bool get _hasChanges {
    final p = ref.read(shopProfileProvider).value;
    if (p == null) return false;
    return _ownerCtrl.text.trim() != p.ownerName ||
        _shopCtrl.text.trim() != p.shopName ||
        _addressCtrl.text.trim() != p.address ||
        _taxCtrl.text.trim() != p.taxCode;
  }

  String? get _taxError => TaxCodeValidator.error(_taxCtrl.text);

  bool get _canSave =>
      !_saving &&
      _hasChanges &&
      _taxError == null &&
      _ownerCtrl.text.trim().isNotEmpty;

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    final current = ref.read(shopProfileProvider).value ?? const ShopProfile();
    final newShopName = _shopCtrl.text.trim();
    await ref
        .read(shopProfileProvider.notifier)
        .save(
          current.copyWith(
            ownerName: _ownerCtrl.text.trim(),
            shopName: newShopName,
            address: _addressCtrl.text.trim(),
            taxCode: _taxCtrl.text.trim(),
          ),
        );
    // Đồng bộ tên quán về nguồn dùng chung (dashboard/thuế đọc từ đây) để
    // hai màn không lệch nhau. Các trường khác của BusinessProfile giữ nguyên.
    // Dùng .value (cached) để không block UI; nếu provider chưa load → bỏ qua.
    final biz = ref.read(businessProfileNotifierProvider).value;
    if (biz != null && biz.businessName != newShopName) {
      await ref
          .read(businessProfileNotifierProvider.notifier)
          .saveBusinessProfile(
            biz.copyWith(
              businessName: newShopName,
              address: _addressCtrl.text.trim().isEmpty
                  ? null
                  : _addressCtrl.text.trim(),
            ),
          );
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Đã lưu thông tin cá nhân')));
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(shopProfileProvider);
    final phone = ref.watch(
      authControllerProvider.select((a) => a.value?.user?.phone ?? ''),
    );
    // Pre-load businessProfileNotifier để _save() có thể đọc .value đồng bộ.
    ref.watch(businessProfileNotifierProvider);
    profileAsync.whenData(_populate);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Thông tin cá nhân'),
        leading: BackButton(onPressed: () => context.pop()),
      ),
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(
          child: Text('Không tải được thông tin. Vui lòng thử lại.'),
        ),
        data: (_) => ListView(
          padding: const EdgeInsets.all(AppSpacing.padding),
          children: [
            AppTextField(
              key: const ValueKey('profile-owner'),
              controller: _ownerCtrl,
              label: 'Tên chủ hộ',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.padding),
            // Số điện thoại chỉ đọc
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Số điện thoại', style: AppTypography.labelLarge),
                const SizedBox(height: 8),
                Container(
                  height: AppSpacing.fieldHeight,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.disabledBackground,
                    borderRadius: BorderRadius.circular(AppSpacing.radius),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          phone.isEmpty ? 'Chưa cập nhật' : phone,
                          style: AppTypography.bodyLarge.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: () => context.push(AppRoutes.phoneChange),
                        child: Text(
                          'Đổi',
                          style: AppTypography.labelLarge.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.padding),
            AppTextField(
              key: const ValueKey('profile-shop'),
              controller: _shopCtrl,
              label: 'Tên quán',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.padding),
            AppTextField(
              key: const ValueKey('profile-address'),
              controller: _addressCtrl,
              label: 'Địa chỉ quán',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.padding),
            AppTextField(
              key: const ValueKey('profile-tax'),
              controller: _taxCtrl,
              label: 'Mã số thuế',
              hint: '10 hoặc 13 số',
              kind: AppTextFieldKind.taxCode,
              errorText: _taxCtrl.text.isNotEmpty ? _taxError : null,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              key: const ValueKey('profile-save'),
              label: 'Lưu thay đổi',
              isLoading: _saving,
              onPressed: _canSave ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}
