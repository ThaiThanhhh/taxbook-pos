import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:go_router/go_router.dart';

class AppBottomNavBar extends StatelessWidget {
  const AppBottomNavBar({required this.selectedIndex, super.key});

  final int selectedIndex;

  static const Map<int, String> _branchRoutes = {
    0: AppRoutes.home,
    1: AppRoutes.reports,
    2: AppRoutes.ledger,
    3: AppRoutes.settings,
  };

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: (index) {
        // Hoãn sang frame sau: gọi context.go/goBranch đồng bộ trong
        // callback của NavigationBar đôi khi đụng lúc widget đang build
        // → điều hướng bị nuốt, app "đứng".
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          _go(context, index);
        });
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: 'Trang chủ',
        ),
        NavigationDestination(
          icon: Icon(Icons.bar_chart_outlined),
          selectedIcon: Icon(Icons.bar_chart),
          label: 'Báo cáo',
        ),
        NavigationDestination(
          icon: Icon(Icons.menu_book_outlined),
          selectedIcon: Icon(Icons.menu_book),
          label: 'Sổ thu chi',
        ),
        NavigationDestination(
          icon: Icon(Icons.more_horiz),
          selectedIcon: Icon(Icons.more_horiz),
          label: 'Thêm',
        ),
      ],
    );
  }

  void _go(BuildContext context, int index) {
    final route = _branchRoutes[index]!;
    // Trong StatefulShellRoute (màn thuộc tab) → goBranch giữ nguyên
    // stack của từng nhánh. Ngoài shell (vd /guide, /notifications) →
    // context.go đưa về tab root.
    final shell = StatefulNavigationShell.maybeOf(context);
    if (shell != null) {
      shell.goBranch(index);
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(route);
    }
  }
}
