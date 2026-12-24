import 'package:dt13_pos/core/constants/app_constants.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/sync/presentation/sync_lifecycle_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class Dt13App extends ConsumerWidget {
  const Dt13App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      // Khóa sáng: widget dùng token sáng. Dark chỉ là dự phòng, chưa chốt.
      themeMode: ThemeMode.light,
      routerConfig: router,
      // F12: gửi outbox khi có mạng lại / app quay lại / vừa lưu đơn.
      // Chạm vùng trống ở BẤT KỲ màn nào thì ẩn bàn phím. `translucent` để
      // vùng trống nhận chạm; nút/ô nhập nằm sâu hơn nên thắng cuộc đua cử
      // chỉ, còn kéo cuộn thắng chạm nên không bị ảnh hưởng.
      builder: (context, child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: SyncLifecycleHost(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
