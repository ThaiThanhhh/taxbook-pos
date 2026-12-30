import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/features/home/data/reminders_repository.dart';
import 'package:dt13_pos/features/home/domain/reminder_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  // Mặc định mở tab Tin chưa đọc để chủ hộ thấy ngay nhắc hạn thuế mới từ máy chủ.
  int _selectedTab = 1;
  bool _notificationsEnabled = true;
  final Set<String> _readReminderIds = {};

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
    final reminders = ref.watch(remindersProvider);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: const AppBackButton(),
        titleSpacing: 4,
        titleTextStyle: AppTypography.titleSmall.copyWith(
          fontSize: 19,
          color: AppColors.onPrimary,
        ),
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
            child: reminders.when(
              data: _buildReminderList,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Không thể tải thông báo: $error',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(remindersProvider),
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReminderList(ReminderListResult result) {
    final items = result.items
        .where((item) {
          final isRead = item.isRead || _readReminderIds.contains(item.id);
          return _selectedTab == 0 ? isRead : !isRead;
        })
        .toList(growable: false);

    if (items.isEmpty) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (result.isOfflineFallback)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.padding,
                0,
                AppSpacing.padding,
                12,
              ),
              child: Text(
                'Ngoại tuyến: danh sách nhắc hạn tạm thời chưa thể đồng bộ.',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.warning,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          if (_selectedTab == 0)
            const Text(
              'Chưa có thông báo nào',
              style: TextStyle(
                fontStyle: FontStyle.italic,
                color: AppColors.textSecondary,
              ),
            )
          else
            const Column(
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
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.padding),
      itemCount: items.length + (result.isOfflineFallback ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (result.isOfflineFallback && index == 0) {
          return Text(
            'Ngoại tuyến: đang hiển thị danh sách nhắc hạn tạm thời.',
            style: AppTypography.bodySmall.copyWith(color: AppColors.warning),
          );
        }
        final item = items[index - (result.isOfflineFallback ? 1 : 0)];
        return _ReminderCard(
          reminder: item,
          isRead: item.isRead || _readReminderIds.contains(item.id),
          onTap: () => _openReminder(item),
        );
      },
    );
  }

  void _openReminder(ReminderItem reminder) {
    setState(() => _readReminderIds.add(reminder.id));
    final destination =
        reminder.type == 'TAX_FILING' || reminder.type == 'TAX_PAYMENT'
        ? AppRoutes.tax
        : AppRoutes.ledger;
    unawaited(context.push(destination));
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.reminder,
    required this.isRead,
    required this.onTap,
  });

  final ReminderItem reminder;
  final bool isRead;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (reminder.type) {
      'TAX_FILING' => (Icons.event_note_outlined, AppColors.warning),
      'TAX_PAYMENT' => (Icons.payments_outlined, AppColors.warning),
      'INVOICE_ERROR' => (Icons.error_outline, AppColors.error),
      _ => (Icons.notifications_none_outlined, AppColors.primary),
    };
    final dueDate = DateTime.tryParse(reminder.dueDate);

    return AppCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(reminder.title, style: AppTypography.titleSmall),
                const SizedBox(height: 4),
                Text(reminder.message, style: AppTypography.bodyMedium),
                const SizedBox(height: 4),
                Text(
                  dueDate == null
                      ? reminder.dueDate
                      : 'Hạn: ${DateFormat('dd/MM/yyyy').format(dueDate)}',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (!isRead)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 6, left: 8),
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }
}
