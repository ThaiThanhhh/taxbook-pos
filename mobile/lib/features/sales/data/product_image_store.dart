import 'dart:io';

import 'package:dt13_pos/features/sales/domain/product_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// image_picker thật cho app.
final class GalleryImagePicker implements ProductImagePicker {
  GalleryImagePicker([ImagePicker? picker]) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<PickedProductImage?> pickFromGallery() async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 80,
    );
    if (file == null) return null;
    final bytes = await File(file.path).readAsBytes();
    return PickedProductImage(path: file.path, bytes: bytes);
  }
}

/// Lưu ảnh vào thư mục app và trả đường dẫn tuyệt đối làm imageKey.
final class FileProductImageStore implements ProductImageStore {
  FileProductImageStore(this._dir);

  final Directory _dir;

  /// Mở thư mục con `product_images` trong Application Support.
  static Future<FileProductImageStore> open() async {
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}${Platform.pathSeparator}product_images');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    return FileProductImageStore(dir);
  }

  @override
  Future<String?> savePicked(PickedProductImage image) async {
    if (image.bytes.isEmpty) return null;
    final name =
        'img_${DateTime.now().microsecondsSinceEpoch}_${image.path.hashCode.abs()}.img';
    final target = File(
      '${_dir.path}${Platform.pathSeparator}$name',
    );
    await target.writeAsBytes(image.bytes, flush: true);
    return target.path;
  }

  @override
  Future<String?> resolve(String imageKey) async {
    final file = File(imageKey);
    if (!file.existsSync()) return null;
    return imageKey;
  }

  @override
  Future<void> remove(String imageKey) async {
    final file = File(imageKey);
    if (file.existsSync()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }
}
