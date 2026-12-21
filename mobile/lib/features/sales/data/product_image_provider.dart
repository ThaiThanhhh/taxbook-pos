import 'package:dt13_pos/features/sales/data/product_image_store.dart';
import 'package:dt13_pos/features/sales/domain/product_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Picker ảnh món cho app. Test override bằng bản giả.
final productImagePickerProvider = Provider<ProductImagePicker>((ref) {
  return GalleryImagePicker();
});

/// Kho ảnh món theo imageKey (đường dẫn tệp tuyệt đối).
final productImageStoreProvider = Provider<ProductImageStore>((ref) {
  throw UnimplementedError(
    'Override productImageStoreProvider trong main() và test.',
  );
});

/// Hàm giúp main gắn store thật (async) vào provider trên đầu app.
Future<void> overrideProductImageStore(ProviderContainer container) async {
  final store = await FileProductImageStore.open();
  container.updateOverrides([
    productImageStoreProvider.overrideWithValue(store),
  ]);
}
