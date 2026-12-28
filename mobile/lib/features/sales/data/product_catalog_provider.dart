import 'dart:convert';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/db/current_account.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_repository.dart';
import 'package:dt13_pos/features/sales/data/remote_product_catalog.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  final env = ref.watch(appEnvProvider);
  const enableCatalogRead = bool.fromEnvironment('ENABLE_BACKEND_CATALOG_READ');
  if (enableCatalogRead &&
      env.flavor == Flavor.dev &&
      !env.useFakeAuth &&
      !env.useFakeSync) {
    final account = ref.watch(currentAccountIdProvider);
    final household = ref.watch(
      authControllerProvider.select((state) => state.value?.householdId),
    );
    if (account == null || household == null || household.isEmpty) {
      return const _NoCatalogSession();
    }
    final api = ProductApi(ref.watch(apiClientProvider));
    return RemoteProductCatalog(
      database: ref.watch(appDatabaseProvider),
      scope: jsonEncode([env.apiBaseUrl, account, household]),
      isCurrentSession: () =>
          ref.mounted &&
          ref.read(currentAccountIdProvider) == account &&
          ref.read(authControllerProvider).value?.householdId == household,
      fetch: (cursor, since) =>
          api.list(limit: 100, cursor: cursor, updatedSince: since),
    );
  }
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

final class _NoCatalogSession implements ProductCatalog {
  const _NoCatalogSession();

  @override
  Future<List<Product>> listForSale() async => const [];
}

/// Đọc món từ [ProductRepository]; nếu được phép và bảng trống thì nạp món
/// mẫu trước. Seed là upsert theo id nên gọi lại (bấm Thử lại) vẫn an toàn.
final class SeedIfEmptyCatalog implements ProductCatalog {
  SeedIfEmptyCatalog(this.repository, {required this.seedIfEmpty});

  final ProductRepository repository;
  final bool seedIfEmpty;

  @override
  Future<List<Product>> listForSale() async {
    if (seedIfEmpty && !await repository.hasAnyProduct()) {
      await repository.seedFromAsset();
    }
    return repository.listForSale();
  }
}
