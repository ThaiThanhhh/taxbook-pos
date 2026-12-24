import 'package:dt13_pos/core/constants/app_constants.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// M-00 · Splash. Chỉ hiển thị; KHÔNG tự điều hướng.
///
/// [authControllerProvider] đang mở lại phiên (đọc kho khóa, làm mới token
/// nếu cần, tối thiểu 600ms). Xong thì router guard tự chuyển sang
/// `/login/phone`, `/onboarding` hoặc `/pos`. Nếu mở phiên lỗi (kho khóa
/// hỏng) thì guard giữ ở đây và màn hiện nút "Thử lại" — không bao giờ kẹt.
class SplashPage extends ConsumerWidget {
  const SplashPage({super.key});

  static const Key retryKey = ValueKey('splash-retry');
  static const Key loadingKey = ValueKey('splash-loading');

  static const String appName = 'Bán Là Có Sổ';
  static const String tagline = 'Bán xong là có sổ, có thuế';
  static const String errorText =
      'Chưa mở được sổ của bạn. Bạn bấm Thử lại nhé.';

  /// Logo asset dùng chung với màn chào mừng và trang chủ.
  static const String logoAsset = 'assets/images/taxbook_logo.png';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = ref.watch(authControllerProvider).hasError;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Nền xanh đậm → icon status bar màu trắng.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.primary,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              return Column(
                children: [
                  // Khối logo + tên + tagline nằm giữa màn hình; thanh
                  // loading / nút thử lại và phiên bản neo đáy.
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _Logo(),
                          const SizedBox(height: 24),
                          Text(
                            appName,
                            textAlign: TextAlign.center,
                            style: AppTypography.headlineLarge.copyWith(
                              color: AppColors.onPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            tagline,
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyMedium.copyWith(
                              color: AppColors.onPrimary.withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (failed)
                    _RetryBlock(
                      onRetry: () => ref.invalidate(authControllerProvider),
                    )
                  else
                    const _LoadingBar(),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Text(
                      'Phiên bản ${AppConstants.appVersion}',
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.onPrimary.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Ô vuông bo 24, nền trắng, logo PNG thật; lỗi tải → icon sổ + dấu tích.
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Logo Bán Là Có Sổ',
      excludeSemantics: true,
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.asset(
          SplashPage.logoAsset,
          width: 96,
          height: 96,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => const Stack(
            alignment: Alignment.center,
            children: [
              Icon(Icons.menu_book_rounded, size: 52, color: AppColors.primary),
              Positioned(
                right: 22,
                bottom: 20,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.check_circle,
                    size: 24,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thanh chạy ngang 160×4, bo 2, nền trắng 20%, phần chạy trắng.
class _LoadingBar extends StatelessWidget {
  const _LoadingBar();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Đang mở sổ bán hàng',
      child: SizedBox(
        key: SplashPage.loadingKey,
        width: 160,
        height: 4,
        child: LinearProgressIndicator(
          minHeight: 4,
          borderRadius: BorderRadius.circular(2),
          backgroundColor: AppColors.onPrimary.withValues(alpha: 0.2),
          color: AppColors.onPrimary,
        ),
      ),
    );
  }
}

/// Trạng thái lỗi: câu giải thích + nút Thử lại (cao 52, bo 14, nền trắng).
class _RetryBlock extends StatelessWidget {
  const _RetryBlock({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Text(
            SplashPage.errorText,
            textAlign: TextAlign.center,
            style: AppTypography.bodyLarge.copyWith(color: AppColors.onPrimary),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              key: SplashPage.retryKey,
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.surface,
                foregroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: AppTypography.button,
              ),
              child: const Text('Thử lại'),
            ),
          ),
        ],
      ),
    );
  }
}
