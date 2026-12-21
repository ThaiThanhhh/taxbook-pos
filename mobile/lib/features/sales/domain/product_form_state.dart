/// Form thêm/sửa sản phẩm (M-21 / F17). Dart thuần: không Flutter, không drift.
library;

/// Bản ghi form đã kiểm tra, sẵn sàng ghi SQLite.
final class ProductFormRecord {
  const ProductFormRecord({
    required this.id,
    required this.name,
    required this.unitPriceVnd,
    required this.unitLabel,
    required this.isActive,
    this.barcode,
    this.imageKey,
    this.clearImage = false,
  });

  final String id;
  final String name;
  final int unitPriceVnd;
  final String unitLabel;
  final bool isActive;

  /// Null hoặc rỗng = không có mã vạch.
  final String? barcode;

  /// imageKey ảnh thật (đường dẫn tệp). Null/empty = giữ nguyên ảnh cũ.
  final String? imageKey;

  /// true = xoá ảnh món khi lưu.
  final bool clearImage;
}

/// Lỗi hiện dưới từng ô. Null = ô đó hợp lệ. Không ném exception.
final class ProductFormErrors {
  const ProductFormErrors({this.name, this.price, this.barcode, this.unit});

  final String? name;
  final String? price;
  final String? barcode;
  final String? unit;

  bool get isValid =>
      name == null && price == null && barcode == null && unit == null;
}

/// Mã vạch đã thuộc một sản phẩm khác. UI hiện câu dưới ô, không crash.
final class ProductBarcodeConflict implements Exception {
  const ProductBarcodeConflict(this.ownerName);

  final String ownerName;
}

/// Kho form. Lớp data cài bằng [ProductRepository] có sẵn.
abstract interface class ProductFormStore {
  Future<ProductFormRecord?> load(String id);

  /// Tên sản phẩm khác đang giữ [barcode]. Null nếu trống hoặc chính [exceptId].
  Future<String?> otherBarcodeOwner(String barcode, {required String exceptId});

  Future<void> save(ProductFormRecord record);

  /// Đặt `is_active = 0`. Không xóa dòng, không đụng đơn cũ.
  Future<void> hide(String id);
}

/// Quy tắc UC-03. Giá là int VND, không dùng double.
abstract final class ProductFormRules {
  static const int minPriceVnd = 1000;
  static const int priceStepVnd = 1000;
  static const int maxNameLength = 80;
  static const int maxPriceDigits = 9;

  /// Đơn vị có trong món mẫu cơm tấm, cộng hộp/kg. Đơn vị lạ khi sửa vẫn giữ.
  static const List<String> units = [
    'phần',
    'ly',
    'cái',
    'quả',
    'tô',
    'chai',
    'lon',
    'hộp',
    'kg',
  ];

  static const String nameRequired = 'Nhập tên sản phẩm.';
  static const String nameTooLong = 'Tên tối đa 80 ký tự.';
  static const String priceRequired = 'Nhập giá bán.';
  static const String priceTooSmall = 'Giá tối thiểu 1.000 đồng.';
  static const String priceStep = 'Giá phải chia hết cho 1.000.';
  static const String barcodeFormat =
      'Mã vạch chỉ gồm chữ và số, từ 4 đến 32 ký tự.';
  static const String unitRequired = 'Chọn đơn vị.';

  static final RegExp _barcode = RegExp(r'^[0-9A-Za-z]{4,32}$');

  static String duplicateBarcode(String ownerName) =>
      'Mã vạch này đã dùng cho «$ownerName».';

  static String? nameError(String raw) {
    final name = raw.trim();
    if (name.isEmpty) return nameRequired;
    if (name.length > maxNameLength) return nameTooLong;
    return null;
  }

  static String? priceError(int? price) {
    if (price == null) return priceRequired;
    if (price < minPriceVnd) return priceTooSmall;
    if (price % priceStepVnd != 0) return priceStep;
    return null;
  }

  static String? barcodeError(String raw) {
    final code = raw.trim();
    if (code.isEmpty) return null;
    if (!_barcode.hasMatch(code)) return barcodeFormat;
    return null;
  }

  static String? unitError(String unit) =>
      unit.trim().isEmpty ? unitRequired : null;

  static ProductFormErrors validate({
    required String name,
    required int? priceVnd,
    required String barcode,
    required String unitLabel,
  }) {
    return ProductFormErrors(
      name: nameError(name),
      price: priceError(priceVnd),
      barcode: barcodeError(barcode),
      unit: unitError(unitLabel),
    );
  }

  /// Numpad. `back` xóa một chữ số. Quá 9 chữ số thì giữ nguyên, không tràn int.
  static int? applyPriceKey(int? current, String key) {
    if (key == 'back') {
      if (current == null) return null;
      final text = '$current';
      if (text.length <= 1) return null;
      return int.parse(text.substring(0, text.length - 1));
    }
    if (!RegExp(r'^[0-9]+$').hasMatch(key)) return current;
    final raw = '${current ?? ''}$key';
    final normalized = raw.replaceFirst(RegExp(r'^0+'), '');
    if (normalized.isEmpty) return 0;
    if (normalized.length > maxPriceDigits) return current;
    return int.parse(normalized);
  }

  static List<String> unitsFor(String current) {
    if (current.isEmpty || units.contains(current)) return units;
    return [current, ...units];
  }
}
