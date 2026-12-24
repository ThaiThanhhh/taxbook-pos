/// F02 – tính tiền giỏ hàng. Dart thuần: không Flutter, không DB, không mạng.
///
/// Tiền là `int` VND, tỷ lệ là basis point (1% = 100, 100% = 10000).
/// Mọi phép chia dùng `~/` (cắt phần dư, không làm tròn nửa lên).
library;

/// Basis point tương ứng 100%.
const int kBasisPointMax = 10000;

/// Lỗi dữ liệu giỏ hàng. `calcCart` ném lỗi thay vì trả tổng 0.
enum CartError implements Exception {
  /// Giỏ không có dòng nào.
  empty,

  /// Số lượng nhỏ hơn 1.
  quantity,

  /// Đơn giá nhỏ hơn 1 đồng.
  price,

  /// Tỷ lệ giảm giá (dòng hoặc đơn) ngoài 0..10000.
  rate,

  /// Giảm giá làm tổng tiền âm.
  negative,
}

/// Một dòng trong giỏ. Chạm cùng một món nhiều lần được gộp thành một dòng
/// tăng số lượng (xem `CartNotifier.add`); chỉ khác ghi chú/giảm giá mới tách dòng.
///
/// [note] là ghi chú của dòng (ví dụ "ít cơm"); [calcCart] không dùng tới.
final class CartLine {
  const CartLine({
    required this.productId,
    required this.name,
    required this.unitPriceVnd,
    required this.quantity,
    this.lineDiscountBp = 0,
    this.note = '',
  });

  final String productId;
  final String name;
  final int unitPriceVnd;
  final int quantity;
  final int lineDiscountBp;
  final String note;

  /// Bản sao đổi số lượng hoặc ghi chú; các trường khác giữ nguyên.
  CartLine copyWith({int? quantity, String? note}) => CartLine(
    productId: productId,
    name: name,
    unitPriceVnd: unitPriceVnd,
    quantity: quantity ?? this.quantity,
    lineDiscountBp: lineDiscountBp,
    note: note ?? this.note,
  );

  @override
  bool operator ==(Object other) =>
      other is CartLine &&
      other.productId == productId &&
      other.name == name &&
      other.unitPriceVnd == unitPriceVnd &&
      other.quantity == quantity &&
      other.lineDiscountBp == lineDiscountBp &&
      other.note == note;

  @override
  int get hashCode => Object.hash(
    productId,
    name,
    unitPriceVnd,
    quantity,
    lineDiscountBp,
    note,
  );

  /// Không in [note]: đó là chữ người dùng gõ, không đưa vào log.
  @override
  String toString() =>
      'CartLine($productId, $name, $unitPriceVnd x $quantity, '
      '-${lineDiscountBp}bp)';
}

/// Kết quả tính tiền.
///
/// - [subtotalVnd]: tổng đơn giá × số lượng, chưa trừ giảm giá.
/// - [lineDiscountVnd]: tổng tiền giảm theo từng dòng.
/// - [orderDiscountVnd]: tiền giảm trên cả đơn, tính sau giảm dòng.
/// - [totalVnd] = subtotal − lineDiscount − orderDiscount.
final class CartTotals {
  const CartTotals({
    required this.subtotalVnd,
    required this.lineDiscountVnd,
    required this.orderDiscountVnd,
    required this.totalVnd,
  });

  final int subtotalVnd;
  final int lineDiscountVnd;
  final int orderDiscountVnd;
  final int totalVnd;

  @override
  bool operator ==(Object other) =>
      other is CartTotals &&
      other.subtotalVnd == subtotalVnd &&
      other.lineDiscountVnd == lineDiscountVnd &&
      other.orderDiscountVnd == orderDiscountVnd &&
      other.totalVnd == totalVnd;

  @override
  int get hashCode =>
      Object.hash(subtotalVnd, lineDiscountVnd, orderDiscountVnd, totalVnd);

  @override
  String toString() =>
      'CartTotals(subtotal: $subtotalVnd, lineDiscount: $lineDiscountVnd, '
      'orderDiscount: $orderDiscountVnd, total: $totalVnd)';
}

/// Tính tổng giỏ hàng. Đây là nơi duy nhất giữ quy tắc tính tiền.
///
/// - Thành tiền dòng = giá × SL − (giá × SL × lineDiscountBp ~/ 10000)
/// - Giảm giá đơn = tổng sau giảm dòng × orderDiscountBp ~/ 10000
///
/// Ném [CartError] khi dữ liệu sai; không kẹp tổng âm về 0.
CartTotals calcCart(List<CartLine> lines, {required int orderDiscountBp}) {
  if (lines.isEmpty) {
    throw CartError.empty;
  }
  _checkRate(orderDiscountBp);

  var subtotalVnd = 0;
  var lineDiscountVnd = 0;
  for (final line in lines) {
    if (line.quantity < 1) {
      throw CartError.quantity;
    }
    if (line.unitPriceVnd < 1) {
      throw CartError.price;
    }
    _checkRate(line.lineDiscountBp);

    final grossVnd = line.unitPriceVnd * line.quantity;
    subtotalVnd += grossVnd;
    lineDiscountVnd += _lineDiscountOf(grossVnd, line.lineDiscountBp);
  }

  final afterLineDiscountVnd = subtotalVnd - lineDiscountVnd;
  final orderDiscountVnd =
      afterLineDiscountVnd * orderDiscountBp ~/ kBasisPointMax;
  final totalVnd = afterLineDiscountVnd - orderDiscountVnd;

  // Với tỷ lệ đã chặn 0..10000 thì không thể âm; giữ kiểm tra phòng khi
  // quy tắc giảm giá thay đổi về sau (ví dụ giảm theo số tiền cố định).
  if (afterLineDiscountVnd < 0 || totalVnd < 0) {
    throw CartError.negative;
  }

  return CartTotals(
    subtotalVnd: subtotalVnd,
    lineDiscountVnd: lineDiscountVnd,
    orderDiscountVnd: orderDiscountVnd,
    totalVnd: totalVnd,
  );
}

/// Thành tiền một dòng sau giảm dòng, cùng công thức với [calcCart].
///
/// Không kiểm tra dữ liệu: dùng cho dòng đã nằm trong giỏ (đã qua
/// [calcCart]). Màn hình dùng hàm này thay vì tự nhân giá × số lượng.
int lineNetVnd(CartLine line) {
  final grossVnd = line.unitPriceVnd * line.quantity;
  return grossVnd - _lineDiscountOf(grossVnd, line.lineDiscountBp);
}

int _lineDiscountOf(int grossVnd, int bp) => grossVnd * bp ~/ kBasisPointMax;

void _checkRate(int bp) {
  if (bp < 0 || bp > kBasisPointMax) {
    throw CartError.rate;
  }
}
