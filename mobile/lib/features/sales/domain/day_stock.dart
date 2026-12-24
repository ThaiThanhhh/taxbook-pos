/// Tồn kho theo ngày (VN day_key). Dart thuần.
library;

/// Một dòng tồn đầu ngày / còn lại.
final class DayStockEntry {
  const DayStockEntry({
    required this.productId,
    required this.openingQty,
    required this.remainingQty,
  });

  final String productId;
  final int openingQty;
  final int remainingQty;
}

/// Đọc/ghi tồn theo ngày. Bản cài đặt: SQLite side-table (không đụng schema F01).
abstract interface class DayStockStore {
  /// Tồn của [dayKey] (`yyMMdd` VN), key = productId.
  Future<Map<String, DayStockEntry>> loadDay(String dayKey);

  /// Nhập/ghi đè tồn đầu ngày. [openings] productId → số lượng ≥ 0.
  /// remaining được đặt = opening (nhập lại đầu ngày).
  Future<void> setOpenings({
    required String dayKey,
    required Map<String, int> openings,
  });

  /// Trừ tồn sau khi bán. Không âm. Bỏ qua món chưa có dòng tồn hôm đó.
  Future<void> consume({
    required String dayKey,
    required Map<String, int> quantities,
  });

  /// Xóa mọi dòng tồn của [productId] (khi xóa sản phẩm).
  Future<void> removeProduct(String productId);
}
