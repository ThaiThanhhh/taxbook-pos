import 'dart:async';
import 'dart:math';

import 'package:dt13_pos/core/constants/app_env.dart';
import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/network/network_providers.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/utils/app_logger.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/ledger/data/bank_statement_repository.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/invoice/presentation/invoice_list_provider.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes_provider.dart';
import 'package:dt13_pos/features/sync/data/bank_match_remote_dio.dart';
import 'package:dt13_pos/features/sync/data/drift_bank_match_outbox_store.dart';
import 'package:dt13_pos/features/sync/data/drift_outbox_store.dart';
import 'package:dt13_pos/features/sync/data/fake_bank_match_remote.dart';
import 'package:dt13_pos/features/sync/data/fake_sync_remote.dart';
import 'package:dt13_pos/features/sync/data/sync_remote_dio.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_remote.dart';
import 'package:dt13_pos/features/sync/domain/bank_match_remote.dart';
import 'package:dt13_pos/features/sync/domain/outbox_store.dart';
import 'package:dt13_pos/features/sync/domain/outbox_worker.dart';
import 'package:dt13_pos/features/sync/domain/sync_coordinator.dart';
import 'package:dt13_pos/features/sync/domain/sync_remote.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'sync_providers.g.dart';

@Riverpod(keepAlive: true)
OutboxStore outboxStore(Ref ref) => DriftOutboxStore(
  ref.watch(appDatabaseProvider),
  salesScope: sandboxSalesRequested
      ? ref.watch(sandboxSalesSessionProvider)?.queue.scope ?? ''
      : null,
);

@Riverpod(keepAlive: true)
OutboxStore bankMatchOutboxStore(Ref ref) =>
    DriftBankMatchOutboxStore(ref.watch(appDatabaseProvider));

@Riverpod(keepAlive: true)
SyncRemote syncRemote(Ref ref) {
  final env = ref.watch(appEnvProvider);
  if (sandboxSalesRequested) {
    final session = ref.watch(sandboxSalesSessionProvider);
    if (session == null) return const _DisabledSalesRemote();
    return SandboxSalesRemote(
      ref.watch(apiClientProvider),
      session.queue,
      loginId: session.loginId,
      verifySession: () => ref
          .read(authControllerProvider.notifier)
          .refreshTokens(loginId: session.loginId),
      onAccepted: () {
        if (!ref.mounted) return;
        ref.invalidate(dailyProfitProvider);
        ref.invalidate(topProductsProvider);
        ref.invalidate(ledgerPageProvider);
        ref.invalidate(invoiceListProvider);
      },
      onStockRefresh: (id) {
        if (ref.mounted) ref.invalidate(sandboxStockProvider(id));
      },
    );
  }
  if (env.useFakeSync) return FakeSyncRemote();
  return SyncRemoteDio(client: ref.watch(apiClientProvider), env: env);
}

final class _DisabledSalesRemote implements SyncRemote {
  const _DisabledSalesRemote();
  @override
  Future<SyncAck> send(String payload, String idempotencyKey) async =>
      throw const SyncTransportException(SyncTransportFailure.connection);
}

@Riverpod(keepAlive: true)
BankMatchRemote bankMatchRemote(Ref ref) {
  final env = ref.watch(appEnvProvider);
  if (env.useFakeSync) return FakeBankMatchRemote();
  return BankMatchRemoteDio(client: ref.watch(apiClientProvider), env: env);
}

/// Đúng MỘT worker cho cả app: mutex F11 nằm trong đối tượng này.
@Riverpod(keepAlive: true)
OutboxWorker outboxWorker(Ref ref) => OutboxWorker(
  store: ref.watch(outboxStoreProvider),
  remote: ref.watch(syncRemoteProvider),
  clock: ref.watch(clockProvider),
  random: Random(),
);

@Riverpod(keepAlive: true)
OutboxWorker bankMatchOutboxWorker(Ref ref) => OutboxWorker(
  store: ref.watch(bankMatchOutboxStoreProvider),
  remote: ref.watch(bankMatchRemoteProvider),
  clock: ref.watch(clockProvider),
  random: Random(),
);

/// Chưa tự chạy: `SyncLifecycleHost` gọi `start()` khi app dựng xong.
@Riverpod(keepAlive: true)
SyncCoordinator syncCoordinator(Ref ref) {
  final coordinator = SyncCoordinator(
    worker: ref.watch(outboxWorkerProvider),
    store: ref.watch(outboxStoreProvider),
    bankMatchWorker: sandboxSalesRequested
        ? null
        : ref.watch(bankMatchOutboxWorkerProvider),
    bankMatchStore: sandboxSalesRequested
        ? null
        : ref.watch(bankMatchOutboxStoreProvider),
    network: ref.watch(networkStatusProvider),
    clock: ref.watch(clockProvider),
    saveRequests: ref.watch(syncRequestHubProvider).requests,
    replayAuxiliary: sandboxSalesRequested
        ? null
        : ref.watch(bankStatementRepositoryProvider).flushPendingActions,
    // Chỉ loại lỗi; không log payload, header hay token.
    onError: (error, stackTrace) => AppLogger.e(
      'Lượt gửi bị lỗi',
      error: error.runtimeType,
      stackTrace: stackTrace,
    ),
  );
  ref.onDispose(() => unawaited(coordinator.dispose()));
  return coordinator;
}
