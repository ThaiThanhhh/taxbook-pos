import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/ports/outbox_queue_entry.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Hàng đợi outbox (pending / sending / failed_*) theo local_seq ASC.
///
/// Test widget override bằng `Stream.value([...])` hoặc `Stream.error(...)`.
final outboxQueueProvider = StreamProvider.autoDispose<List<OutboxQueueEntry>>(
  (ref) => ref
      .watch(appDatabaseProvider)
      .watchOutboxQueue(salesPattern: ref.watch(sandboxSalesPatternProvider)),
  retry: (_, _) => null,
);
