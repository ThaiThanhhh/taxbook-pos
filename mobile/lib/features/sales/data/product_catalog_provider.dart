import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/db/current_account.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/sales/data/product_repository.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'product_catalog_provider.g.dart';

/// Chỉ tài khoản demo (fake auth, flavor dev) được nạp sẵn món mẫu để demo
/// ngay. Mọi tài khoản thật/mới bắt đầu với danh sách món **trống** và tự thêm
/// món đầu tiên. Prod không bao giờ tự nạp.
bool shouldSeedDemoProducts({
  required bool fakeAuth,
  required bool isDemoAccount,
}) => fakeAuth && isDemoAccount;

/// Danh mục món cho màn bán.
///
/// Test widget override provider này bằng một [ProductCatalog] giả.
@Riverpod(keepAlive: true)
ProductCatalog productCatalog(Ref ref) {
  final repository = ProductRepository(
    database: ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  );
  return SeedIfEmptyCatalog(
    repository,
    seedIfEmpty: shouldSeedDemoProducts(
      fakeAuth: ref.watch(appEnvProvider).useFakeAuth,
      isDemoAccount: ref.watch(isDemoAccountProvider),
    ),
  );
}

/// Đọc món từ [ProductRepository]; nếu được phép và bảng trống thì nạp món
/// mẫu trước. Seed là upsert theo id nên gọi lại (bấm Thử lại) vẫn an toàn.
final class SeedIfEmptyCatalog implements ProductCatalog {
  SeedIfEmptyCatalog(this._repository, {required this.seedIfEmpty});

  final ProductRepository _repository;
  final bool seedIfEmpty;

  @override
  Future<List<Product>> listForSale() async {
    if (seedIfEmpty && !await _repository.hasAnyProduct()) {
      await _repository.seedFromAsset();
    }
    return _repository.listForSale();
  }
}
