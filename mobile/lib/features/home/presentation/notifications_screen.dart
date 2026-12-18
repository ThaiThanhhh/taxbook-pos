import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:flutter/material.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int _selectedTab = 0;
  bool _notificationsEnabled = true;

  void _toggleNotifications() {
    setState(() => _notificationsEnabled = !_notificationsEnabled);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            _notificationsEnabled
                ? 'Bạn đã mở thông báo'
                : 'Bạn đã tắt thông báo',
          ),
        ),
      );
  }

  Widget _filterTab({required String label, required int tab}) {
    final selected = _selectedTab == tab;
    return Expanded(
      child: Material(
        color: selected ? AppColors.primaryContainer : AppColors.surface,
        child: InkWell(
          onTap: () => setState(() => _selectedTab = tab),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? AppColors.primary : AppColors.textSecondary,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: const AppBackButton(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        title: const Text('Thông báo'),
        actions: [
          IconButton(
            tooltip: _notificationsEnabled ? 'Tắt thông báo' : 'Mở thông báo',
            onPressed: _toggleNotifications,
            icon: Icon(
              _notificationsEnabled
                  ? Icons.notifications_outlined
                  : Icons.notifications_off_outlined,
            ),
          ),
        ],
      ),
      bottomNavigationBar: const AppBottomNavBar(selectedIndex: 3),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: Row(
                children: [
                  _filterTab(label: 'Đã đọc', tab: 0),
                  Container(width: 1, height: 48, color: AppColors.border),
                  _filterTab(label: 'Tin chưa đọc', tab: 1),
                ],
              ),
            ),
          ),
          Expanded(
            child: _selectedTab == 0
                ? const Center(
                    child: Text(
                      'Chưa có thông báo nào',
                      style: TextStyle(
                        fontStyle: FontStyle.italic,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.mark_email_read_outlined,
                          size: 56,
                          color: AppColors.textSecondary,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Bạn không có tin chưa đọc',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
