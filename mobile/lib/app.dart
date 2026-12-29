import 'package:dt13_pos/core/constants/app_constants.dart';
import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/onboarding/data/household_onboarding.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:dt13_pos/features/sync/presentation/sync_lifecycle_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class Dt13App extends ConsumerWidget {
  const Dt13App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    ref.watch(restoreHouseholdProvider);
    final replayOffline = sandboxSalesRequested
        ? ref.watch(sandboxSalesEnabledProvider)
        : ref.watch(appEnvProvider).shouldReplayOffline;

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      // Khóa sáng: widget dùng token sáng. Dark chỉ là dự phòng, chưa chốt.
      themeMode: ThemeMode.light,
      routerConfig: router,
      // F12: gửi outbox khi có mạng lại / app quay lại / vừa lưu đơn.
      builder: (context, child) {
        final screen = child ?? const SizedBox.shrink();
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: replayOffline ? SyncLifecycleHost(child: screen) : screen,
        );
      },
    );
  }
}
