import 'dart:async';

import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/ports/order_history_dao.dart';
import 'package:dt13_pos/features/sales/data/drift_order_history_dao.dart';
import 'package:dt13_pos/features/sync/data/sandbox_sales_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const int orderHistoryPageSize = 30;

typedef OrderHistoryQuery = ({OrderHistoryFilter filter, int offset});

const OrderHistoryQuery _initialQuery = (
  filter: noOrderHistoryFilter,
  offset: 0,
);

final orderHistoryDaoProvider = Provider<OrderHistoryDao>(
  (ref) => DriftOrderHistoryDao(
    ref.watch(appDatabaseProvider),
    salesPattern: ref.watch(sandboxSalesPatternProvider),
  ),
);

final orderHistoryQueryProvider = NotifierProvider.autoDispose(
  OrderHistoryQueryController.new,
);

final orderHistoryPageProvider = StreamProvider.autoDispose<OrderHistoryPage>(
  (ref) {
    final query = ref.watch(orderHistoryQueryProvider);
    return ref
        .watch(orderHistoryDaoProvider)
        .watchPage(
          limit: orderHistoryPageSize,
          offset: query.offset,
          filter: query.filter,
        );
  },
  // Hiện lỗi ngay, để người bán chủ động bấm Thử lại.
  retry: (_, _) => null,
);

/// Giữ truy vấn đã áp dụng tách biệt với chữ vẫn đang gõ trong ô tìm.
final class OrderHistoryQueryController extends Notifier<OrderHistoryQuery> {
  static const _debounce = Duration(milliseconds: 300);
  Timer? _timer;

  @override
  OrderHistoryQuery build() {
    ref.onDispose(_cancelSearch);
    return _initialQuery;
  }

  void search(String rawCode) {
    _cancelSearch();
    final code = rawCode.trim();
    if (code == state.filter.code) return;
    _timer = Timer(_debounce, () {
      _timer = null;
      _applyFilter((options: state.filter.options, code: code));
    });
  }

  void setOptions(OrderHistoryOptions options) {
    _applyFilter((options: options, code: state.filter.code));
  }

  void clearFilters() {
    _cancelSearch();
    if (state != _initialQuery) state = _initialQuery;
  }

  void goToOffset(int offset) {
    if (offset >= 0 && offset != state.offset) {
      state = (filter: state.filter, offset: offset);
    }
  }

  void _applyFilter(OrderHistoryFilter filter) {
    if (filter != state.filter) state = (filter: filter, offset: 0);
  }

  void _cancelSearch() {
    _timer?.cancel();
    _timer = null;
  }
}
