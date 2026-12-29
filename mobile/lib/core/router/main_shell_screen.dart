import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/widgets/double_back_exit.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Khung điều hướng chính: thanh 4 tab ở đáy.
///
/// Thứ tự tab trùng thứ tự `StatefulShellBranch` trong `app_router.dart`:
/// 0 Trang chủ · 1 Báo cáo · 2 Sổ thu chi · 3 Thêm.
class MainShellScreen extends StatelessWidget {
  const MainShellScreen({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  /// Key của thanh điều hướng, dùng trong test.
  static const Key barKey = ValueKey('main-nav-bar');

  static const List<NavigationDestination> destinations = [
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
      icon: Icon(Icons.more_horiz_outlined),
      selectedIcon: Icon(Icons.more_horiz),
      label: 'Thêm',
    ),
  ];

  void _onSelected(int index) {
    // Bấm lại tab đang mở → về màn gốc của tab đó.
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  /// Back hệ thống: đang ở tab khác → về tab Trang chủ; đã ở Trang chủ thì
  /// bấm hai lần mới thoát (xử lý trong [DoubleBackExit]).
  bool _onBack() {
    if (navigationShell.currentIndex == 0) return false;
    navigationShell.goBranch(0);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return DoubleBackExit(
      onBack: _onBack,
      child: Scaffold(
        body: navigationShell,
        bottomNavigationBar: NavigationBar(
          key: barKey,
          backgroundColor: AppColors.surface,
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: _onSelected,
          destinations: destinations,
        ),
      ),
    );
  }
}
