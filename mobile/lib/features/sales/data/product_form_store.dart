import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/features/sales/data/product_repository.dart';
import 'package:dt13_pos/features/sales/domain/product_form_state.dart';

/// Adapter: form gọi [ProductRepository] có sẵn, không mở mạng.
final class RepositoryProductFormStore implements ProductFormStore {
  const RepositoryProductFormStore(this._repository);

  factory RepositoryProductFormStore.open({
    required AppDatabase database,
    required Clock clock,
  }) {
    return RepositoryProductFormStore(
      ProductRepository(database: database, clock: clock),
    );
  }

  final ProductRepository _repository;

  @override
  Future<ProductFormRecord?> load(String id) async {
    final row = await _repository.readProductForm(id);
    if (row == null) return null;
    return ProductFormRecord(
      id: row.id,
      name: row.name,
      unitPriceVnd: row.unitPriceVnd,
      unitLabel: row.unitLabel,
      isActive: row.isActive,
      barcode: row.barcode,
      imageKey: row.imageKey,
      clearImage: row.imageKey == null,
    );
  }

  @override
  Future<String?> otherBarcodeOwner(
    String barcode, {
    required String exceptId,
  }) async {
    final owner = await _repository.barcodeOwner(barcode);
    if (owner == null || owner.id == exceptId) return null;
    return owner.name;
  }

  @override
  Future<void> save(ProductFormRecord record) async {
    try {
      await _repository.writeProduct(
        id: record.id,
        name: record.name,
        unitPriceVnd: record.unitPriceVnd,
        unitLabel: record.unitLabel,
        isActive: record.isActive,
        barcode: record.barcode,
        imageKey: record.imageKey,
        clearImage: record.clearImage,
      );
    } on ProductBarcodeTaken catch (error) {
      throw ProductBarcodeConflict(error.ownerName);
    }
  }

  @override
  Future<void> delete(String id) => _repository.deleteProduct(id);
}
