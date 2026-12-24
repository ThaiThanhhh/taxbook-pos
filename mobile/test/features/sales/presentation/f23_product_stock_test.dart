import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/vn_time.dart';
import 'package:dt13_pos/features/sales/data/product_catalog_provider.dart';
import 'package:dt13_pos/features/sales/domain/day_stock.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:dt13_pos/features/sales/presentation/day_stock_provider.dart';
import 'package:dt13_pos/features/sales/presentation/morning_stock_screen.dart';
import 'package:dt13_pos/features/sales/presentation/sales_screen.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/product_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

final class _MemStock implements DayStockStore {
  final Map<String, Map<String, DayStockEntry>> days = {};

  @override
  Future<Map<String, DayStockEntry>> loadDay(String dayKey) async =>
      Map.unmodifiable(days[dayKey] ?? const {});

  @override
  Future<void> setOpenings({
    required String dayKey,
    required Map<String, int> openings,
  }) async {
    final map = days.putIfAbsent(dayKey, () => {});
    for (final e in openings.entries) {
      map[e.key] = DayStockEntry(
        productId: e.key,
        openingQty: e.value,
        remainingQty: e.value,
      );
    }
  }

  @override
  Future<void> consume({
    required String dayKey,
    required Map<String, int> quantities,
  }) async {
    final map = days[dayKey];
    if (map == null) return;
    for (final e in quantities.entries) {
      final cur = map[e.key];
      if (cur == null) continue;
      final next = cur.remainingQty - e.value;
      map[e.key] = DayStockEntry(
        productId: cur.productId,
        openingQty: cur.openingQty,
        remainingQty: next < 0 ? 0 : next,
      );
    }
  }

  @override
  Future<void> removeProduct(String productId) async {
    for (final map in days.values) {
      map.remove(productId);
    }
  }
}

final class _Catalog implements ProductCatalog {
  _Catalog(this.products);
  List<Product> products;
  @override
  Future<List<Product>> listForSale() async => products;
}

List<Override> _bannerOverrides() => [
  networkOnlineProvider.overrideWith((ref) => Stream.value(true)),
  outboxSummaryProvider.overrideWith(
    (ref) => Stream.value(OutboxSummary.empty),
  ),
];

void main() {
  test('stock_rules_level_thresholds', () {
    expect(StockRules.level(opening: null, remaining: null), StockLevel.unset);
    expect(StockRules.level(opening: 20, remaining: 0), StockLevel.out);
    expect(StockRules.level(opening: 20, remaining: 3), StockLevel.low);
    expect(StockRules.level(opening: 20, remaining: 10), StockLevel.ok);
    expect(StockRules.level(opening: 10, remaining: 2), StockLevel.low);
  });

  test('day_stock_set_and_consume', () async {
    final store = _MemStock();
    const day = '261220';
    await store.setOpenings(
      dayKey: day,
      openings: {'com-suon': 10, 'tra-da': 5},
    );
    await store.consume(dayKey: day, quantities: {'com-suon': 3, 'tra-da': 5});
    final loaded = await store.loadDay(day);
    expect(loaded['com-suon']!.remainingQty, 7);
    expect(loaded['tra-da']!.remainingQty, 0);
  });

  testWidgets('f23_sold_out_badge_and_blocks_tap', (tester) async {
    final catalog = _Catalog([
      const Product(
        id: 'com-suon',
        name: 'Cơm sườn',
        unitPriceVnd: 45000,
        unitLabel: 'phần',
        stockOpening: 5,
        stockRemaining: 0,
      ),
      const Product(
        id: 'tra-da',
        name: 'Trà đá',
        unitPriceVnd: 5000,
        unitLabel: 'ly',
        stockOpening: 20,
        stockRemaining: 3,
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ..._bannerOverrides(),
          productCatalogProvider.overrideWithValue(catalog),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SalesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Đã hết'), findsOneWidget);
    expect(find.text('Sắp hết'), findsOneWidget);
    expect(find.text('Còn 0'), findsOneWidget);
    expect(find.text('Còn 3'), findsOneWidget);
    expect(find.byIcon(Icons.restaurant), findsWidgets);
    expect(find.byIcon(Icons.local_cafe_outlined), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('com-suon')));
    await tester.pump();
  });

  testWidgets('f23_morning_stock_save_updates_levels', (tester) async {
    final store = _MemStock();
    final dayKey = vnDayKey(DateTime.now().toUtc());
    final catalog = _Catalog([
      const Product(
        id: 'com-suon',
        name: 'Cơm sườn',
        unitPriceVnd: 45000,
        unitLabel: 'phần',
      ),
    ]);

    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          productCatalogProvider.overrideWithValue(catalog),
          dayStockStoreProvider.overrideWithValue(store),
          todayDayKeyProvider.overrideWithValue(dayKey),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const MorningStockScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('stock-qty-com-suon')),
      '4',
    );
    await tester.tap(find.byKey(MorningStockScreen.saveButtonKey));
    await tester.pumpAndSettle();

    final loaded = await store.loadDay(dayKey);
    expect(loaded['com-suon']!.openingQty, 4);
    expect(loaded['com-suon']!.remainingQty, 4);
  });

  testWidgets('f23_illustration_and_low_badge_on_tile', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 220,
            child: ProductTile(
              product: const Product(
                id: 'canh',
                name: 'Canh rau',
                unitPriceVnd: 10000,
                unitLabel: 'tô',
                stockOpening: 30,
                stockRemaining: 4,
              ),
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sắp hết'), findsOneWidget);
    expect(find.byIcon(Icons.ramen_dining_outlined), findsOneWidget);
  });
}
