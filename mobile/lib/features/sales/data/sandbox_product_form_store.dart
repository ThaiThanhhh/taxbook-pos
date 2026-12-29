import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes.dart';
import 'package:dt13_pos/features/sales/domain/product_form_state.dart';

final class SandboxProductFormStore implements ProductFormStore {
  SandboxProductFormStore(this.api, this.writes, this.createSector);

  final ProductApi api;
  final SandboxCatalogWrites writes;
  final Future<ProductSectorCode> Function() createSector;
  ProductRemote? _loaded;

  Future<ProductFormRecord?> pendingCreate() => writes.pendingCreate();

  Future<ProductRemote?> _find(String id) async {
    String? cursor;
    final seen = <String>{};
    do {
      writes.checkSession();
      final page = await api.list(limit: 100, cursor: cursor);
      writes.checkSession();
      for (final item in page.items) {
        if (item.id == id) return item;
      }
      cursor = page.nextCursor;
      if (cursor != null && (cursor.isEmpty || !seen.add(cursor))) {
        throw const FormatException('Invalid Catalog cursor');
      }
    } while (cursor != null);
    return null;
  }

  @override
  Future<ProductFormRecord?> load(String id) async {
    _loaded = null;
    final product = await _find(id);
    _loaded = product;
    return product == null
        ? null
        : ProductFormRecord(
            id: product.id,
            name: product.name,
            unitPriceVnd: product.priceVnd,
            unitLabel: product.unit,
            isActive: product.isActive,
            barcode: product.barcode,
          );
  }

  // Server uniqueness is authoritative; a preflight read could prevent replay
  // of a create whose ACK was lost.
  @override
  Future<String?> otherBarcodeOwner(
    String barcode, {
    required String exceptId,
  }) async => null;

  Future<void> createProduct(ProductFormRecord form) async {
    await writes.createFromForm(form, createSector);
  }

  @override
  Future<void> save(ProductFormRecord record) async {
    final original = _loaded;
    if (original == null || original.id != record.id) {
      throw const CatalogWriteNeedsReview();
    }
    await _update(
      original,
      ProductUpdateRequest(
        version: original.version,
        name: record.name,
        unit: record.unitLabel,
        priceVnd: record.unitPriceVnd,
        sectorCode: original.sectorCode,
        sku: original.sku,
        barcode: record.barcode,
        isActive: record.isActive,
      ),
    );
  }

  @override
  Future<void> hide(String id) async {
    final original = _loaded;
    if (original == null || original.id != id)
      throw const CatalogWriteNeedsReview();
    await _update(
      original,
      ProductUpdateRequest(
        version: original.version,
        name: original.name,
        unit: original.unit,
        priceVnd: original.priceVnd,
        sectorCode: original.sectorCode,
        sku: original.sku,
        barcode: original.barcode,
        isActive: false,
      ),
    );
  }

  Future<void> _update(
    ProductRemote original,
    ProductUpdateRequest input,
  ) async {
    writes.checkSession();
    // Clear the previous version while the result is unknown. Only a fresh
    // load may make the form writable again; do not transparently retry PUT.
    _loaded = null;
    try {
      final reply = await api.update(original.id, input);
      writes.checkSession();
      if (reply.id != original.id || reply.version != original.version + 1) {
        throw const CatalogWriteNeedsReview();
      }
      _loaded = reply;
    } on ProductApiException catch (error) {
      if (error.kind == ProductApiErrorKind.validation ||
          error.kind == ProductApiErrorKind.duplicateBarcode) {
        _loaded = original;
        rethrow;
      }
      throw const CatalogWriteNeedsReview();
    }
  }
}
