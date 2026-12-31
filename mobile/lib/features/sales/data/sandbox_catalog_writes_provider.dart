import 'dart:convert';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/utils/uuid_v7_id_generator.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/onboarding/data/household_providers.dart';
import 'package:dt13_pos/features/sales/data/product_api.dart';
import 'package:dt13_pos/features/sales/data/product_remote_dto.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes.dart';
import 'package:dt13_pos/features/sales/data/sandbox_product_form_store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final sandboxCatalogWriteRequestedProvider = Provider<bool>((ref) {
  const enable = bool.fromEnvironment('ENABLE_BACKEND_CATALOG_WRITE');
  final env = ref.watch(appEnvProvider);
  return enable && env.flavor == Flavor.dev && !env.useFakeAuth && !env.useFakeSync;
});

final sandboxCatalogWriteEnabledProvider = Provider<bool>((ref) {
  const readEnabled = bool.fromEnvironment('ENABLE_BACKEND_CATALOG_READ');
  return ref.watch(sandboxCatalogWriteRequestedProvider) &&
      readEnabled &&
      isSandboxCatalogWriteTarget(
        ref.watch(appEnvProvider),
        platform: defaultTargetPlatform,
        isWeb: kIsWeb,
      );
});

bool isSandboxCatalogWriteTarget(
  AppEnv env, {
  required TargetPlatform platform,
  required bool isWeb,
}) {
  final url = Uri.tryParse(env.apiBaseUrl);
  if (!env.pauseOfflineReplay || url == null) {
    return false;
  }
  // HTTP loopback (backend chạy trên máy dev): chỉ host loopback hoặc alias
  // 10.0.2.2 của Android emulator. Không chấp nhận http qua tunnel/mạng.
  if (url.scheme == 'http') {
    return const {'127.0.0.1', 'localhost'}.contains(url.host) ||
        (!isWeb && platform == TargetPlatform.android && url.host == '10.0.2.2');
  }
  // HTTPS tunnel Phase2: host của API_BASE_URL phải trùng PHASE2_ALLOWED_HOST
  // và là subdomain Cloudflare. Không mở .trytexture.io hay host HTTPS khác.
  if (url.scheme == 'https') {
    const suffix = '.trycloudflare.com';
    final allowed = env.phase2AllowedHost;
    final host = url.host.toLowerCase();
    return allowed.isNotEmpty &&
        host == allowed &&
        allowed.endsWith(suffix) &&
        allowed.length > suffix.length;
  }
  return false;
}

final sandboxCatalogWritesProvider = Provider<SandboxCatalogWrites?>((ref) {
  if (!ref.watch(sandboxCatalogWriteEnabledProvider)) return null;
  final identity = authControllerProvider.select((state) {
    final auth = state.value;
    if (auth?.localPinVerified != true || !auth!.householdSetupDone) {
      return (null, null, null);
    }
    return (auth.user?.id, auth.householdId, auth.loginId);
  });
  final (account, household, login) = ref.watch(identity);
  if (account == null || household == null || login == null) return null;
  final api = ProductApi(ref.watch(apiClientProvider));
  final ids = UuidV7IdGenerator(ref.watch(clockProvider));
  return SandboxCatalogWrites(
    database: ref.watch(appDatabaseProvider),
    scope: jsonEncode([
      ref.watch(appEnvProvider).apiBaseUrl,
      account,
      household,
    ]),
    isCurrentSession: () =>
        ref.mounted && ref.read(identity) == (account, household, login),
    newId: ids.newId,
    create: api.create,
    stockIn: api.stockIn,
    stock: api.stock,
  );
});

final sandboxProductFormStoreProvider =
    Provider.autoDispose<SandboxProductFormStore?>((ref) {
      final writes = ref.watch(sandboxCatalogWritesProvider);
      if (writes == null) return null;
      final household = ref.watch(householdRepositoryProvider);
      return SandboxProductFormStore(
        ProductApi(ref.watch(apiClientProvider)),
        writes,
        () async {
          final profile = await household?.readCurrent();
          writes.checkSession();
          return ProductSectorCode.parse(profile?.industry?.code);
        },
      );
    });

final sandboxStockProvider = FutureProvider.autoDispose
    .family<({InventoryBalanceRemote balance, int? pending}), String>((
      ref,
      id,
    ) async {
      final writes = ref.watch(sandboxCatalogWritesProvider);
      if (writes == null) throw StateError('No sandbox stock session');
      final pending = await writes.pendingQuantity(id);
      final balance = await writes.readStock(id);
      return (balance: balance, pending: pending);
    });
