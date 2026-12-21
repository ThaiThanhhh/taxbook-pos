import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:dt13_pos/features/settings/widgets/settings_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// F04 – Màn Tùy chỉnh chính: avatar + tên chủ hộ + tên quán, và 5 thẻ:
/// Thông tin cá nhân, Thông tin ngân hàng, Bảo mật, Tiện ích & hỗ trợ, Đăng xuất.
///
/// Đăng xuất hỏi xác nhận rồi chỉ xoá phiên. Không đụng DB cục bộ.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

/// Số mục chưa gửi lên máy chủ lúc đăng xuất.
final class LogoutPendingSync {
  const LogoutPendingSync({
    this.profile = false,
    this.bank = false,
    this.orders = 0,
  });

  final bool profile;
  final bool bank;
  final int orders;

  int get count => (profile ? 1 : 0) + (bank ? 1 : 0) + orders;

  bool get hasPending => count > 0;
}

/// Câu trong hộp thoại đăng xuất. Không nói dữ liệu trên máy bị xóa.
String logoutPendingMessage(LogoutPendingSync pending) {
  if (!pending.hasPending) {
    return 'Bạn sẽ quay lại màn đăng nhập. Đơn hàng và cài đặt chưa đồng bộ '
        'vẫn được giữ trên máy này.';
  }
  final parts = <String>[
    if (pending.profile) 'hồ sơ quán',
    if (pending.bank) 'thông tin ngân hàng',
    if (pending.orders > 0) '${pending.orders} đơn hàng',
  ];
  return 'Còn ${parts.join(', ')} chưa gửi lên máy chủ. '
      'Nên đồng bộ trước khi đăng xuất, nếu không máy khác sẽ không thấy. '
      'Dữ liệu vẫn được giữ trên máy này.';
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const String logoutErrorMessage =
      'Không thể đăng xuất. Vui lòng thử lại.';

  bool _isLoggingOut = false;

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);

    try {
      // Xóa phiên → router guard tự đưa về màn chào mừng.
      await ref.read(authControllerProvider.notifier).logout();
    } on Exception {
      if (!mounted) return;
      setState(() => _isLoggingOut = false);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Đăng xuất chưa thành công'),
          content: const Text(logoutErrorMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
      return;
    }

    if (!mounted) return;
    context.go(AppRoutes.welcome);
  }

  Future<LogoutPendingSync> _pendingSync() async {
    var profile = false;
    var bank = false;
    var orders = 0;
    try {
      profile = (await ref.read(shopProfileProvider.future)).pendingSync;
    } catch (_) {}
    try {
      bank = (await ref.read(bankSettingsProvider.future)).pendingSync;
    } catch (_) {}
    try {
      final summary = ref.read(outboxSummaryProvider).value;
      if (summary != null) {
        orders = summary.waiting + summary.needsReview;
      } else {
        final loaded = await ref.read(outboxSummaryProvider.future);
        orders = loaded.waiting + loaded.needsReview;
      }
    } catch (_) {}
    return LogoutPendingSync(profile: profile, bank: bank, orders: orders);
  }

  Future<void> _confirmLogout() async {
    final pending = await _pendingSync();
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Đăng xuất?'),
        content: Text(logoutPendingMessage(pending)),
        actions: [
          TextButton(
            key: const ValueKey('logout-cancel'),
            onPressed: () => Navigator.of(context).pop('stay'),
            child: const Text('Ở lại'),
          ),
          if (pending.hasPending)
            TextButton(
              key: const ValueKey('logout-sync'),
              onPressed: () => Navigator.of(context).pop('sync'),
              child: const Text('Đồng bộ trước'),
            ),
          FilledButton(
            key: const ValueKey('logout-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.onError,
            ),
            onPressed: () => Navigator.of(context).pop('logout'),
            child: const Text('Đăng xuất'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'sync') {
      ref.read(syncRequestHubProvider).requestSync();
      if (pending.orders > 0) {
        await context.push(AppRoutes.syncStatus);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Hồ sơ và ngân hàng đã lưu trên máy. Sẽ gửi khi có kết nối máy chủ.',
              ),
            ),
          );
      }
      return;
    }
    if (choice == 'logout') await _logout();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider.select((a) => a.value?.user));
    final profile = ref.watch(shopProfileProvider).value;
    ref.watch(outboxSummaryProvider);

    final ownerName = (profile?.ownerName.isNotEmpty ?? false)
        ? profile!.ownerName
        : auth?.fullName ?? '';
    final shopName = (profile?.shopName.isNotEmpty ?? false)
        ? profile!.shopName
        : 'Quán của bạn';

    return Scaffold(
      appBar: AppBar(title: const Text('Tùy chỉnh')),
      body: _isLoggingOut
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.padding),
              children: [
                _OwnerHeader(ownerName: ownerName, shopName: shopName),
                const SizedBox(height: AppSpacing.padding),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      SettingsTile(
                        key: const ValueKey('settings-tile-profile'),
                        icon: Icons.person_outline_rounded,
                        title: 'Thông tin cá nhân',
                        onTap: () => context.push(AppRoutes.settingsProfile),
                      ),
                      const SettingsDivider(),
                      SettingsTile(
                        key: const ValueKey('settings-tile-bank'),
                        icon: Icons.account_balance_outlined,
                        title: 'Thông tin ngân hàng',
                        onTap: () => context.push(AppRoutes.settingsBank),
                      ),
                      const SettingsDivider(),
                      SettingsTile(
                        key: const ValueKey('settings-tile-security'),
                        icon: Icons.lock_outline_rounded,
                        title: 'Bảo mật',
                        onTap: () => context.push(AppRoutes.settingsSecurity),
                      ),
                      const SettingsDivider(),
                      SettingsTile(
                        key: const ValueKey('settings-tile-support'),
                        icon: Icons.help_outline_rounded,
                        title: 'Tiện ích và hỗ trợ',
                        onTap: () => context.push(AppRoutes.settingsSupport),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.padding),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: SettingsTile(
                    key: const ValueKey('settings-tile-logout'),
                    icon: Icons.logout_rounded,
                    title: 'Đăng xuất',
                    iconColor: AppColors.error,
                    titleColor: AppColors.error,
                    showArrow: false,
                    onTap: _confirmLogout,
                  ),
                ),
              ],
            ),
    );
  }
}

/// Avatar tròn (chữ cái đầu tên) + tên chủ hộ + tên quán.
class _OwnerHeader extends StatelessWidget {
  const _OwnerHeader({required this.ownerName, required this.shopName});

  final String ownerName;
  final String shopName;

  @override
  Widget build(BuildContext context) {
    final initial = ownerName.trim().isEmpty
        ? '?'
        : ownerName.trim().characters.first.toUpperCase();

    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: const BoxDecoration(
            color: AppColors.primaryContainer,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: AppTypography.headlineMedium.copyWith(
              color: AppColors.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          ownerName.isEmpty ? 'Chủ quán' : ownerName,
          style: AppTypography.titleSmall.copyWith(
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          shopName,
          style: AppTypography.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
