/// Món bán trên màn hình bán hàng. Dart thuần: không Flutter, không drift.
library;

/// Mức tồn trong ngày (sau khi đã nhập đầu ngày).
enum StockLevel {
  /// Chưa nhập tồn hôm nay → không cảnh báo.
  unset,

  /// Còn hàng đủ.
  ok,

  /// Sắp hết (còn ≤ ngưỡng).
  low,

  /// Hết hàng.
  out,
}

/// Ngưỡng cảnh báo gần hết.
abstract final class StockRules {
  /// Còn ≤ [lowAbsolute] phần/ly → low (khi đã nhập tồn).
  static const int lowAbsolute = 5;

  /// Hoặc còn ≤ [lowRatio] * opening (làm tròn lên).
  static const double lowRatio = 0.15;

  static StockLevel level({required int? opening, required int? remaining}) {
    if (opening == null || remaining == null) return StockLevel.unset;
    if (remaining <= 0) return StockLevel.out;
    final ratioCap = (opening * lowRatio).ceil().clamp(1, opening);
    final threshold = lowAbsolute < ratioCap ? lowAbsolute : ratioCap;
    if (remaining <= threshold) return StockLevel.low;
    return StockLevel.ok;
  }
}

/// Một món trong danh mục. Giá là `int` VND.
final class Product {
  const Product({
    required this.id,
    required this.name,
    required this.unitPriceVnd,
    required this.unitLabel,
    this.imageKey,
    this.stockOpening,
    this.stockRemaining,
  });

  final String id;
  final String name;
  final int unitPriceVnd;
  final String unitLabel;

  /// Khóa ảnh minh họa (map icon/màu). Null → suy từ [id]/[name].
  final String? imageKey;

  /// Tồn đầu ngày (null = chưa nhập hôm nay).
  final int? stockOpening;

  /// Tồn còn lại trong ngày (null = chưa nhập hôm nay).
  final int? stockRemaining;

  StockLevel get stockLevel =>
      StockRules.level(opening: stockOpening, remaining: stockRemaining);

  bool get isSoldOut => stockLevel == StockLevel.out;

  bool get isLowStock => stockLevel == StockLevel.low;

  @override
  bool operator ==(Object other) =>
      other is Product &&
      other.id == id &&
      other.name == name &&
      other.unitPriceVnd == unitPriceVnd &&
      other.unitLabel == unitLabel &&
      other.imageKey == imageKey &&
      other.stockOpening == stockOpening &&
      other.stockRemaining == stockRemaining;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    unitPriceVnd,
    unitLabel,
    imageKey,
    stockOpening,
    stockRemaining,
  );

  @override
  String toString() =>
      'Product($id, $name, $unitPriceVnd/$unitLabel, stock=$stockRemaining)';
}

/// Nguồn danh mục món cho màn bán. Data layer implement, test dùng bản giả.
abstract interface class ProductCatalog {
  /// Các món đang bán, theo thứ tự hiện trên lưới. Lỗi đọc DB được ném ra.
  Future<List<Product>> listForSale();
}
