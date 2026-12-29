import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'outbox_summary_provider.g.dart';

/// Số đơn chờ gửi / cần xem, tự cập nhật mỗi khi bảng `outbox` đổi (lưu đơn,
/// worker ghi kết quả). Test widget override bằng `Stream.value(...)`.
@riverpod
Stream<OutboxSummary> outboxSummary(Ref ref) => ref
    .watch(appDatabaseProvider)
    .watchOutboxSummary(salesPattern: ref.watch(sandboxSalesPatternProvider));
