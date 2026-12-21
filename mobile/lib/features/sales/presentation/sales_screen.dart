import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/sales/domain/cart_calc.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:dt13_pos/features/sales/presentation/cart_notifier.dart';
import 'package:dt13_pos/features/sales/presentation/sales_products_provider.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/cart_bar.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/cart_panel.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/product_tile.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/sync_banner.dart';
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
            tooltip: 'Tồn đầu ngày',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () async {
              await context.push<void>(AppRoutes.morningStock);
            },
          ),
          IconButton(
            tooltip: 'Thêm sản phẩm',
            icon: const Icon(Icons.add),
            onPressed: () async {
              await context.push<void>(AppRoutes.productNew);
            },
          ),
          IconButton(
            tooltip: 'Đơn đã bán',
            icon: const Icon(Icons.receipt_long),
            onPressed: () async {
              await context.push<void>(AppRoutes.history);
            },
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
          return GestureDetector(
            onLongPress: () {
              unawaited(
                context.push<void>(AppRoutes.productEditLocation(product.id)),
              );
            },
            child: ProductTile(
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
            ),
          );
        },
      ),
    );
  }
}
