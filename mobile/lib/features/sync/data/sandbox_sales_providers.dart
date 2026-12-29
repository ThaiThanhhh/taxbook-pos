import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/utils/uuid_v7_id_generator.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes_provider.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_queue.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const sandboxSalesRequested = bool.fromEnvironment('ENABLE_BACKEND_SALES_SYNC');

final sandboxSalesEnabledProvider = Provider<bool>(
  (ref) =>
      sandboxSalesRequested && ref.watch(sandboxCatalogWriteEnabledProvider),
);

final sandboxSalesSessionProvider =
    Provider<({SandboxSalesQueue queue, String loginId})?>((ref) {
      if (!ref.watch(sandboxSalesEnabledProvider)) return null;
      final catalog = ref.watch(sandboxCatalogWritesProvider);
      final login = ref.watch(
        authControllerProvider.select((auth) => auth.value?.loginId),
      );
      if (catalog == null || login == null) return null;
      return (
        queue: SandboxSalesQueue(
          database: ref.watch(appDatabaseProvider),
          catalogScope: catalog.scope,
          isCurrentSession: () => ref.mounted && catalog.isCurrentSession(),
          newId: UuidV7IdGenerator(ref.watch(clockProvider)).newId,
        ),
        loginId: login,
      );
    });

final sandboxSalesPatternProvider = Provider<String?>((ref) {
  if (!sandboxSalesRequested) return null;
  final scope = ref.watch(sandboxSalesSessionProvider)?.queue.scope;
  return '$sandboxSalesPrefix${scope ?? ''}",%';
});
