import 'package:dt13_pos/core/db/db_values.dart';
import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/app_logger.dart';
import 'package:dt13_pos/core/widgets/app_button.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/sales/data/save_order_provider.dart';
import 'package:dt13_pos/features/sales/presentation/cart_notifier.dart';
import 'package:dt13_pos/features/sales/presentation/day_stock_provider.dart';
import 'package:dt13_pos/features/sales/presentation/sales_products_provider.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Thanh đáy màn bán: số món, tổng tiền và nút Thu tiền (cao 52).
///
/// Tổng lấy từ `CartState.totals` (do calcCart tính), không tự nhân giá.
/// Nút Thu tiền tắt khi giỏ rỗng hoặc số giảm lớn hơn tạm tính.
///
/// Luồng F09: bấm Thu tiền → push /payment với [CheckoutRequest] →
/// await [PaymentResult] → gọi [SaveOrder] → xóa giỏ → hiện SnackBar.
class CartBar extends ConsumerStatefulWidget {
  const CartBar({super.key});

  static const String savedPrefix = 'Đã lưu đơn';
  static const String failedMessage = 'Chưa lưu được đơn. Bấm lại để thử.';

  static String savedMessage(String tempNumber) =>
      '${CartBar.savedPrefix} $tempNumber';

  @override
  ConsumerState<CartBar> createState() => _CartBarState();
}

class _CartBarState extends ConsumerState<CartBar> {
  bool _saving = false;

  Future<void> _onPayPressed() async {
    final cart = ref.read(cartProvider);
    if (_saving || cart.isEmpty || cart.orderDiscountRejected) return;

    // Dựng CheckoutRequest từ trạng thái giỏ — không truyền CartLine sang port.
    final request = CheckoutRequest(
      totalVnd: cart.totals.totalVnd,
      itemCount: cart.itemCount,
    );

    // Push /payment và chờ PaymentResult.
    final result = await context.push<PaymentResult>(
      AppRoutes.payment,
      extra: request,
    );

    // Người dùng bấm Back hoặc pop mà không xác nhận → result = null.
    if (result == null) return;
    if (!mounted) return;

    setState(() => _saving = true);

    final messenger = ScaffoldMessenger.of(context);
    final method = result.method == 'cash'
        ? PaymentMethod.cash
        : PaymentMethod.bankQr;

    String message;
    try {
      final lines = cart.lines;
      final saved = await ref
          .read(saveOrderProvider)
          .call(
            lines,
            orderDiscountBp: cart.orderDiscountBp,
            paymentMethod: method,
          );
      // Trừ tồn hôm nay (nếu đã nhập đầu ngày). Không chặn lưu đơn khi lỗi tồn.
      if (!sandboxSalesRequested)
        try {
          final qty = <String, int>{};
          for (final line in lines) {
            qty.update(
              line.productId,
              (v) => v + line.quantity,
              ifAbsent: () => line.quantity,
            );
          }
          await ref
              .read(dayStockStoreProvider)
              .consume(dayKey: ref.read(todayDayKeyProvider), quantities: qty);
          ref.invalidate(salesProductsProvider);
        } catch (stockError, stockStack) {
          AppLogger.e(
            'Không trừ được tồn sau bán',
            error: stockError,
            stackTrace: stockStack,
          );
        }
      if (mounted) ref.read(cartProvider.notifier).clear();
      message = sandboxSalesRequested
          ? 'Đã lưu đơn ${saved.tempNumber}, chờ máy chủ xác nhận.'
          : CartBar.savedMessage(saved.tempNumber);
    } on SalesDependencyMissing {
      message =
          'Sản phẩm chưa được máy chủ xác nhận hoặc phiên sandbox chưa sẵn sàng.';
    } catch (error, stackTrace) {
      AppLogger.e('Không lưu được đơn', error: error, stackTrace: stackTrace);
      message = CartBar.failedMessage;
    }

    if (!mounted) return;
    setState(() => _saving = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(cartProvider);
    final itemCount = cart.itemCount;
    final enabled = !cart.isEmpty && !cart.orderDiscountRejected && !_saving;

    return Material(
      color: AppColors.surface,
      shape: const Border(top: BorderSide(color: AppColors.border)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.padding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text('$itemCount món', style: AppTypography.bodyLarge),
                  const SizedBox(width: AppSpacing.padding),
                  Expanded(
                    child: MoneyText(
                      cart.totals.totalVnd,
                      style: AppTypography.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PrimaryButton(
                label: 'Thu tiền',
                size: AppButtonSize.large,
                isLoading: _saving,
                onPressed: enabled ? _onPayPressed : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
