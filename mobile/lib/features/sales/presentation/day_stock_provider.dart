import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/features/sales/data/drift_day_stock_store.dart';
import 'package:dt13_pos/features/sales/data/product_catalog_provider.dart';
import 'package:dt13_pos/features/sales/data/product_repository.dart';
import 'package:dt13_pos/features/sales/domain/day_stock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Side-table tồn theo ngày — cùng DB máy với [ProductRepository].
final dayStockStoreProvider = Provider<DayStockStore>((ref) {
  final catalog = ref.watch(productCatalogProvider);
  if (catalog is SeedIfEmptyCatalog) return catalog.repository.dayStock;
  if (catalog is ProductRepository) return catalog.dayStock;
  return DriftDayStockStore(ref.watch(appDatabaseProvider));
});

/// day_key VN hôm nay theo clock app.
final todayDayKeyProvider = Provider<String>((ref) {
  return vnDayKey(ref.watch(clockProvider).nowUtc());
});
