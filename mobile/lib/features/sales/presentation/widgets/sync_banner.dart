import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Chữ trên banner (F12). Một câu duy nhất cho mỗi trạng thái.
abstract final class SyncBannerCopy {
  static const String offline = 'Không có mạng. Đơn vẫn lưu trên máy.';
  static const String allSent = 'Đã gửi hết';

  /// Có mạng nhưng chưa đọc xong số đơn trên máy.
  static const String checking = 'Đang xem đơn chờ gửi';
  static const String waitingPrefix = 'Chờ gửi: ';
  static const String reviewSuffix = ' đơn cần xem';

  /// N > 0 → `Chờ gửi: N`; thêm `P đơn cần xem` khi P > 0.
  static String waiting(int n, int p) {
    final buffer = StringBuffer('$waitingPrefix$n');
    if (p > 0) buffer.write(', $p$reviewSuffix');
    return buffer.toString();
  }

  static String reviewOnly(int p) => '$p$reviewSuffix';
}

/// Banner trạng thái gửi đơn (F12), thay cho chữ 'Đang bán trên máy'.
///
/// - offline (hoặc chưa biết mạng): vàng, đơn vẫn lưu trên máy.
/// - có mạng, chưa đếm xong: 'Đang xem đơn chờ gửi'.
/// - P > 0: đỏ, có đơn server từ chối, người bán cần xem.
/// - N > 0: xanh primary, đơn chờ gửi / gửi lại.
/// - còn lại (đã gửi hết): xanh success.
///
/// Semantics label bằng đúng câu đang hiện trên màn.
class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Chưa biết trạng thái mạng thì coi là offline (an toàn: không hứa "đã gửi").
    final online = ref.watch(networkOnlineProvider).value ?? false;
    final counts = ref.watch(outboxSummaryProvider).value;
    final n = counts?.waiting ?? 0;
    final p = counts?.needsReview ?? 0;

    final (text, icon, background, foreground) = !online
        ? (
            SyncBannerCopy.offline,
            Icons.wifi_off,
            AppColors.warningContainer,
            AppColors.warning,
          )
        : counts == null
        ? (
            SyncBannerCopy.checking,
            Icons.sync,
            AppColors.primaryContainer,
            AppColors.onPrimaryContainer,
          )
        : p > 0
        ? (
            n > 0 ? SyncBannerCopy.waiting(n, p) : SyncBannerCopy.reviewOnly(p),
            Icons.error_outline,
            AppColors.errorContainer,
            AppColors.error,
          )
        : n > 0
        ? (
            SyncBannerCopy.waiting(n, p),
            Icons.sync,
            AppColors.primaryContainer,
            AppColors.onPrimaryContainer,
          )
        : (
            SyncBannerCopy.allSent,
            Icons.check_circle,
            AppColors.successContainer,
            AppColors.success,
          );

    return Semantics(
      container: true,
      liveRegion: true,
      // Label bằng đúng câu đang hiện; bỏ semantics của Text con để TalkBack
      // không đọc hai lần và label không bị ghép thêm chữ.
      label: text,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTapTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.padding,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: background,
          border: const Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Icon(icon, color: foreground),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: AppTypography.bodyLarge.copyWith(
                  fontWeight: FontWeight.w500,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
