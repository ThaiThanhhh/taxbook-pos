import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_profile.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// F04 + F10 – Cài đặt: đăng xuất và thông tin chuyển khoản.
///
/// Đăng xuất CHỈ xoá token qua [tokenStorageProvider] rồi về màn đăng nhập.
/// Không đụng DB cục bộ: đơn hàng chưa đồng bộ vẫn phải còn trên máy.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const String logoutErrorMessage =
      'Không thể đăng xuất. Vui lòng thử lại.';

  bool _isLoggingOut = false;
  bool _hasError = false;

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    setState(() {
      _isLoggingOut = true;
      _hasError = false;
    });

    try {
      await ref.read(tokenStorageProvider).clear();
    } on Exception {
      if (!mounted) return;
      setState(() {
        _isLoggingOut = false;
        _hasError = true;
      });
      return;
    }

    if (!mounted) return;
    context.go(AppRoutes.login);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt')),
      bottomNavigationBar: const AppBottomNavBar(selectedIndex: 3),
      body: _hasError
          ? ErrorState(
              title: 'Đăng xuất chưa thành công',
              message: logoutErrorMessage,
              onRetry: _logout,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.padding,
                AppSpacing.padding,
                AppSpacing.padding,
                24,
              ),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Tài khoản',
                        style: AppTypography.titleSmall.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.padding / 2),
                      Text(
                        'Đăng xuất khỏi thiết bị này. Đơn hàng chưa đồng bộ '
                        'vẫn được giữ trên máy.',
                        style: AppTypography.bodyLarge.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.padding),
                      PrimaryButton(
                        label: 'Đăng xuất',
                        isLoading: _isLoggingOut,
                        onPressed: _isLoggingOut ? null : _logout,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.padding),
                const _BankSettingsCard(),
                const SizedBox(height: AppSpacing.padding),
                const _UtilitiesCard(),
              ],
            ),
    );
  }
}

/// Card cài đặt chuyển khoản (F10).
class _BankSettingsCard extends ConsumerStatefulWidget {
  const _BankSettingsCard();

  static const Key binFieldKey = ValueKey('settings-bank-bin');
  static const Key accountNumberFieldKey = ValueKey(
    'settings-bank-account-number',
  );
  static const Key accountNameFieldKey = ValueKey('settings-bank-account-name');
  static const Key saveButtonKey = ValueKey('settings-bank-save');

  @override
  ConsumerState<_BankSettingsCard> createState() => _BankSettingsCardState();
}

class _BankSettingsCardState extends ConsumerState<_BankSettingsCard> {
  final TextEditingController _binCtrl = TextEditingController();
  final TextEditingController _accountCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  bool _dirty = false;
  bool _saving = false;
  bool _populated = false;

  @override
  void dispose() {
    _binCtrl.dispose();
    _accountCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  /// Điền giá trị vào controller lần đầu khi data tải xong.
  void _populate(BankSettings s) {
    if (_populated) return; // người dùng đang chỉnh, không ghi đè
    _populated = true;
    _binCtrl.text = s.bankBin;
    _accountCtrl.text = s.accountNumber;
    _nameCtrl.text = s.accountName;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final settings = BankSettings(
      bankBin: _binCtrl.text.trim(),
      accountNumber: _accountCtrl.text.trim(),
      accountName: _nameCtrl.text.trim(),
    );
    await ref.read(bankSettingsProvider.notifier).save(settings);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _dirty = false;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Đã lưu thông tin chuyển khoản')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(bankSettingsProvider);

    // Điền form khi load xong, chỉ lần đầu.
    settingsAsync.whenData(_populate);

    final isLoading = settingsAsync.isLoading;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Chuyển khoản',
            style: AppTypography.titleSmall.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.padding / 2),
          Text(
            'Thông tin hiện trên mã QR khi khách chọn chuyển khoản.',
            style: AppTypography.bodyLarge.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.padding),
          if (isLoading) ...[
            const Center(child: CircularProgressIndicator()),
          ] else ...[
            AppTextField(
              key: _BankSettingsCard.binFieldKey,
              controller: _binCtrl,
              label: 'Mã ngân hàng (BIN)',
              kind: AppTextFieldKind.taxCode,
              onChanged: (_) => setState(() => _dirty = true),
            ),
            const SizedBox(height: AppSpacing.padding),
            AppTextField(
              key: _BankSettingsCard.accountNumberFieldKey,
              controller: _accountCtrl,
              label: 'Số tài khoản',
              kind: AppTextFieldKind.taxCode,
              onChanged: (_) => setState(() => _dirty = true),
            ),
            const SizedBox(height: AppSpacing.padding),
            AppTextField(
              key: _BankSettingsCard.accountNameFieldKey,
              controller: _nameCtrl,
              label: 'Tên chủ tài khoản',
              onChanged: (_) => setState(() => _dirty = true),
            ),
            const SizedBox(height: AppSpacing.padding),
            PrimaryButton(
              key: _BankSettingsCard.saveButtonKey,
              label: 'Lưu',
              isLoading: _saving,
              onPressed: _dirty && !_saving ? _save : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _UtilitiesCard extends ConsumerWidget {
  const _UtilitiesCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BusinessProfile? profile = ref
        .watch(businessProfileNotifierProvider)
        .value;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tiện ích & Hỗ trợ',
            style: AppTypography.titleSmall.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.padding / 2),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.smart_toy_outlined),
            title: const Text('Trợ lý AI hỏi đáp thuế HKDN 2026'),
            subtitle: const Text('Tra cứu ngưỡng thuế, tỷ lệ tính và hóa đơn'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.assistant),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.store_outlined),
            title: const Text('Hồ sơ hộ kinh doanh'),
            subtitle: Text(
              profile != null
                  ? '${profile.businessName} (MST: ${profile.taxCode})'
                  : 'Chưa thiết lập thông tin hộ kinh doanh',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.onboarding),
          ),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.help_outline),
            title: const Text('Hướng dẫn sử dụng'),
            subtitle: const Text('Quy trình bán hàng, ghi sổ và kê khai thuế'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.guide),
          ),
        ],
      ),
    );
  }
}
