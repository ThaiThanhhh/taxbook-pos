import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/features/settings/widgets/settings_tile.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Tùy chỉnh → Bảo mật.
/// Hai thẻ: thay đổi số điện thoại và thay đổi mã PIN.
class SecurityScreen extends StatelessWidget {
  const SecurityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bảo mật'),
        leading: BackButton(onPressed: () => context.pop()),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: AppCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              SettingsTile(
                key: const ValueKey('security-tile-phone'),
                icon: Icons.smartphone_rounded,
                title: 'Thay đổi số điện thoại',
                subtitle: 'Cần xác thực OTP, yêu cầu có mạng',
                onTap: () => context.push(AppRoutes.phoneChange),
              ),
              const SettingsDivider(),
              SettingsTile(
                key: const ValueKey('security-tile-pin'),
                icon: Icons.pin_outlined,
                title: 'Thay đổi mã PIN',
                subtitle: 'Dùng được khi mất mạng',
                onTap: () => context.push(AppRoutes.pinChange),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
