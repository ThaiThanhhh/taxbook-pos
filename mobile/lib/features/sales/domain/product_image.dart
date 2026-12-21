/// F24 — ảnh món (upload thật, lưu file local). Dart thuần.
library;

/// Kết quả chọn ảnh từ thiết bị.
final class PickedProductImage {
  const PickedProductImage({required this.path, required this.bytes});

  /// Đường dẫn tệp gốc do picker trả về.
  final String path;

  /// Nội dung ảnh (PNG/JPEG) để copy sang thư mục app.
  final List<int> bytes;
}

/// Port chọn + lưu ảnh món. Test dùng bản giả; app dùng image_picker.
abstract interface class ProductImagePicker {
  /// Mở gallery máy. Null khi người dùng hủy.
  Future<PickedProductImage?> pickFromGallery();
}

/// Port đọc ảnh món đã lưu theo `imageKey`.
abstract interface class ProductImageStore {
  /// Copy ảnh vào thư mục app, trả imageKey mới (đường dẫn tuyệt đối).
  /// Null khi picker hủy hoặc bytes rỗng.
  Future<String?> savePicked(PickedProductImage image);

  /// Đường dẫn ảnh của `imageKey`, null nếu tệp không tồn tại.
  Future<String?> resolve(String imageKey);

  /// Xóa ảnh (khi bỏ ảnh khỏi món). Im lặng nếu tệp không có.
  Future<void> remove(String imageKey);
}
