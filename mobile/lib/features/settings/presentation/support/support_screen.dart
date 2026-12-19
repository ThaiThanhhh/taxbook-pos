import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/features/auth/presentation/login_flow.dart';
import 'package:dt13_pos/features/settings/widgets/settings_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

/// Tùy chỉnh → Tiện ích và hỗ trợ.
/// Ba thẻ: trợ lý AI, hotline 1900 1234, hướng dẫn sử dụng.
class SupportScreen extends ConsumerWidget {
  const SupportScreen({super.key});

  /// Số hotline. Đổi ở đây khi có số thật.
  static const String hotlineNumber = '19001234';
  static const String hotlineDisplay = '1900 1234';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(loginOnlineProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tiện ích và hỗ trợ'),
        leading: BackButton(onPressed: () => context.pop()),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  SettingsTile(
                    key: const ValueKey('support-tile-ai'),
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'Trợ lý AI hỏi đáp thuế',
                    subtitle: online ? 'Hỏi về thuế, sổ sách…' : 'Cần có mạng',
                    iconColor: online ? AppColors.primary : AppColors.muted,
                    onTap: online
                        ? () => context.push(AppRoutes.assistant)
                        : () => unawaited(_showOfflineDialog(context)),
                  ),
                  const SettingsDivider(),
                  SettingsTile(
                    key: const ValueKey('support-tile-hotline'),
                    icon: Icons.phone_outlined,
                    title: 'Hotline hỗ trợ',
                    subtitle: hotlineDisplay,
                    onTap: () => unawaited(_callHotline()),
                  ),
                  const SettingsDivider(),
                  SettingsTile(
                    key: const ValueKey('support-tile-guide'),
                    icon: Icons.menu_book_outlined,
                    title: 'Hướng dẫn sử dụng',
                    subtitle: 'Bán đơn, ghi chi phí, xem thuế…',
                    onTap: () => context.push(AppRoutes.support),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _callHotline() async {
    final uri = Uri.parse('tel:$hotlineNumber');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _showOfflineDialog(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cần có mạng'),
        content: Text(
          'Trợ lý AI cần kết nối internet. '
          'Vui lòng bật Wi-Fi hoặc dữ liệu di động rồi thử lại.',
          style: AppTypography.bodyLarge.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Đã hiểu'),
          ),
        ],
      ),
    );
  }
}
