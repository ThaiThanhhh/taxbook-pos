import 'dart:io';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:dt13_pos/features/sales/presentation/product_illustration.dart';
import 'package:flutter/material.dart';

/// Ô món trên lưới bán: ảnh minh họa, tên, giá, badge tồn.
///
/// Hết hàng → [onTap] không gọi, badge "Đã hết". Gần hết → badge "Sắp hết".
class ProductTile extends StatelessWidget {
  const ProductTile({required this.product, required this.onTap, super.key});

  static const int nameMaxLines = 2;
  static const double imageSize = 44;

  /// Chiều cao ô theo cỡ chữ hệ thống + ảnh minh họa.
  static double heightFor(TextScaler scaler) {
    final nameHeight =
        scaler.scale(AppTypography.bodyLarge.fontSize!) *
        AppTypography.bodyLarge.height! *
        nameMaxLines;
    final priceHeight =
        scaler.scale(AppTypography.money.fontSize!) *
        AppTypography.money.height!;
    const gap = 8;
    const slack = 4;
    return AppSpacing.padding * 2 +
        imageSize +
        8 +
        nameHeight +
        gap +
        priceHeight +
        slack;
  }

  final Product product;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final soldOut = product.isSoldOut;
    final low = product.isLowStock;
    final art = ProductIllustration.forProduct(
      id: product.id,
      name: product.name,
      imageKey: product.imageKey,
    );

    return Semantics(
      button: true,
      enabled: !soldOut,
      label: soldOut ? '${product.name}, đã hết' : product.name,
      child: Opacity(
        opacity: soldOut ? 0.55 : 1,
        child: AppCard(
          onTap: soldOut ? null : onTap,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: imageSize,
                    height: imageSize,
                    decoration: BoxDecoration(
                      color: art.background,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: _tileImage(product.imageKey, art),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Text(
                      product.name,
                      style: AppTypography.bodyLarge,
                      maxLines: nameMaxLines,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: MoneyText(product.unitPriceVnd),
                  ),
                  if (product.stockRemaining != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Còn ${product.stockRemaining}',
                      style: AppTypography.labelSmall.copyWith(
                        fontSize: 10,
                        color: soldOut
                            ? AppColors.error
                            : low
                            ? AppColors.warning
                            : AppColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
              if (soldOut || low)
                Positioned(
                  top: 0,
                  right: 0,
                  child: _StockBadge(soldOut: soldOut),
                ),
            ],
          ),
        ),
      ),
    );
  }
  Widget _tileImage(
    String? imageKey,
    ({IconData icon, Color background, Color foreground}) art,
  ) {
    final key = imageKey?.trim() ?? '';
    if (key.isEmpty) {
      return Icon(art.icon, color: art.foreground, size: 26);
    }
    final file = File(key);
    if (!file.existsSync()) {
      return Icon(art.icon, color: art.foreground, size: 26);
    }
    return Image.file(
      file,
      width: imageSize,
      height: imageSize,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) =>
          Icon(art.icon, color: art.foreground, size: 26),
    );
  }
}

class _StockBadge extends StatelessWidget {
  const _StockBadge({required this.soldOut});

  final bool soldOut;

  @override
  Widget build(BuildContext context) {
    final bg = soldOut ? AppColors.errorLight : AppColors.warningLight;
    final fg = soldOut ? AppColors.error : AppColors.warning;
    final label = soldOut ? 'Đã hết' : 'Sắp hết';
    return Container(
      key: ValueKey(soldOut ? 'badge-out' : 'badge-low'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: AppTypography.labelSmall.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
