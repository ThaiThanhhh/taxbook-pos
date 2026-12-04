import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/sales/domain/cart_calc.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:dt13_pos/features/sales/presentation/cart_notifier.dart';
import 'package:dt13_pos/features/sales/presentation/sales_products_provider.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/cart_bar.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/cart_panel.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/product_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Màn bán hàng (F06, F07): lưới món đọc từ DB, khung giỏ (từng dòng + giảm
/// cả đơn) và thanh tổng ở đáy.
///
/// Bốn trạng thái: đang tải (vòng tròn), lỗi (Thử lại), 0 món, có món.
/// Banner trên cùng luôn hiện, kể cả khi đang tải hoặc lỗi.
class SalesScreen extends ConsumerWidget {
  const SalesScreen({super.key});

  static const String title = 'Bán hàng';
  static const String emptyTitle = 'Chưa có món';
  static const String errorMessage = 'Không đọc được danh sách món trên máy.';

  /// Key lưới món đang bán, dùng trong test.
  static const Key productGridKey = ValueKey('sales-product-grid');

  /// Khung giỏ không được cao hơn mức này, để lưới món còn chỗ lướt.
  static const double cartPanelMaxFactor = 0.4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(salesProductsProvider);

    // Bấm Thử lại thì hiện lại vòng tròn, không giữ màn lỗi cũ.
    final body = products.when(
      skipLoadingOnRefresh: false,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => ErrorState(
        message: errorMessage,
        onRetry: () => ref.invalidate(salesProductsProvider),
      ),
      data: (value) => value.isEmpty
          ? const EmptyState(title: emptyTitle, icon: Icons.restaurant_menu)
          : _ProductGrid(products: value),
    );

    final hasProducts =
        !products.isLoading && (products.value?.isNotEmpty ?? false);

    return Scaffold(
      appBar: AppBar(
        title: const Text(title),
        actions: [
          IconButton(
            tooltip: 'Đơn đã bán',
            icon: const Icon(Icons.receipt_long),
            onPressed: () => context.go(AppRoutes.history),
          ),
          IconButton(
            tooltip: 'Cài đặt',
            icon: const Icon(Icons.settings),
            onPressed: () => context.go(AppRoutes.settings),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SyncBanner(),
              Expanded(child: body),
              if (hasProducts)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight:
                        constraints.maxHeight * SalesScreen.cartPanelMaxFactor,
                  ),
                  child: const CartPanel(),
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: hasProducts ? const CartBar() : null,
    );
  }
}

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

class _ProductGrid extends ConsumerStatefulWidget {
  const _ProductGrid({required this.products});

  final List<Product> products;

  @override
  ConsumerState<_ProductGrid> createState() => _ProductGridState();
}

class _ProductGridState extends ConsumerState<_ProductGrid> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tileHeight = ProductTile.heightFor(MediaQuery.textScalerOf(context));
    return Scrollbar(
      controller: _controller,
      thumbVisibility: widget.products.length > 4,
      child: GridView.builder(
        key: SalesScreen.productGridKey,
        controller: _controller,
        primary: false,
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.padding),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 200,
          mainAxisExtent: tileHeight,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: widget.products.length,
        itemBuilder: (context, index) {
          final product = widget.products[index];
          return ProductTile(
            key: ValueKey(product.id),
            product: product,
            onTap: () => ref
                .read(cartProvider.notifier)
                .add(
                  CartLine(
                    productId: product.id,
                    name: product.name,
                    unitPriceVnd: product.unitPriceVnd,
                    quantity: 1,
                  ),
                ),
          );
        },
      ),
    );
  }
}
