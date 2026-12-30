import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:flutter/foundation.dart';

/// Khớp schema TopProduct trong api/openapi.yaml.
@immutable
class TopProduct {
  const TopProduct({
    required this.productId,
    required this.name,
    required this.qty,
    required this.revenueVnd,
  });

  factory TopProduct.fromJson(Map<String, dynamic> json) {
    final productId = json['product_id'];
    final name = json['name'];
    if (productId is! String || name is! String) {
      throw const FormatException('Dữ liệu sản phẩm bán chạy không hợp lệ.');
    }
    return TopProduct(
      productId: productId,
      name: name,
      qty: MoneyFormat.parseJsonInt(json['qty'], field: 'qty'),
      revenueVnd: MoneyFormat.parseJsonInt(
        json['revenue_vnd'],
        field: 'revenue_vnd',
      ),
    );
  }

  final String productId;
  final String name;
  final int qty;
  final int revenueVnd;
}
