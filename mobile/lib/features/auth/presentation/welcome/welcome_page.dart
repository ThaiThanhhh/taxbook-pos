import 'package:dt13_pos/core/constants/app_constants.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Màn chào mừng — điểm vào đầu tiên khi chưa đăng nhập.
///
/// Logo + tên app + tagline, một nút chính "Đăng ký" và link
/// "Tôi đã có tài khoản". Cả hai đều dẫn tới `/login/phone`: luồng nhập số
/// tự tách người mới (chưa có số → đăng ký) và người cũ (OTP → vào app).
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  static const Key registerKey = ValueKey('welcome-register');
  static const Key signInLinkKey = ValueKey('welcome-signin-link');

  static const String appName = 'bán là có sổ';
  static const String tagline = 'Bán xong là có sổ, có thuế';
  static const String heroText = 'Chào mừng bạn đến với bán là có sổ';
  static const String registerLabel = 'Đăng ký';
  static const String signInLabel = 'Tôi đã có tài khoản';

  /// Logo cách đỉnh 220dp trên khung 390×844; màn thấp hơn thì co theo tỉ lệ.
  static const double _designHeight = 844;
  static const double _logoTop = 220;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Nền xanh đậm → icon status bar màu trắng.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.primary,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final top = box.maxHeight * _logoTop / _designHeight;
              return Column(
                children: [
                  SizedBox(height: top.clamp(24, _logoTop)),
                  const _Logo(),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      appName,
                      textAlign: TextAlign.center,
                      style: AppTypography.headlineLarge.copyWith(
                        color: AppColors.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      tagline,
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium.copyWith(
                        color: AppColors.onPrimary.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton(
                        key: registerKey,
                        onPressed: () => context.go(AppRoutes.authRegister),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.surface,
                          foregroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: AppTypography.button,
                        ),
                        child: const Text(registerLabel),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: TextButton(
                      key: signInLinkKey,
                      onPressed: () => context.go(AppRoutes.authLogin),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        foregroundColor: AppColors.onPrimary,
                      ),
                      child: Text(
                        signInLabel,
                        style: AppTypography.labelLarge.copyWith(
                          color: AppColors.onPrimary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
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

/// Ô vuông bo 24, nền trắng, hình sổ + dấu tích màu primary (đồng bộ splash).
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Logo bán là có sổ',
      excludeSemantics: true,
      child: Container(
        width: 96,
        height: 96,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: const Stack(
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
    );
  }
}
