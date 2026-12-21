import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:dt13_pos/core/db/app_database.dart';
import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/ports/id_generator.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/features/sales/data/product_form_store.dart';
import 'package:dt13_pos/features/sales/data/product_repository.dart';
import 'package:dt13_pos/features/sales/domain/product_form_state.dart';
import 'package:dt13_pos/features/sales/presentation/product_form_page.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/sync_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime nowUtc() => DateTime.utc(2026, 12, 7, 3, 0);
}

final class _SeqIds implements IdGenerator {
  int n = 0;

  @override
  String newId() => 'prod-${++n}';
}

final class _ScriptStore implements ProductFormStore {
  _ScriptStore(this._loads);

  final List<Future<ProductFormRecord?> Function()> _loads;
  int calls = 0;
  int saves = 0;

  @override
  Future<ProductFormRecord?> load(String id) => _loads[calls++]();

  @override
  Future<String?> otherBarcodeOwner(
    String barcode, {
    required String exceptId,
  }) async => null;

  @override
  Future<void> save(ProductFormRecord record) async => saves++;

  @override
  Future<void> hide(String id) async {}
}

Future<AppDatabase> _openDb() async {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.open();
  return db;
}

ProductRepository _repo(AppDatabase db) =>
    ProductRepository(database: db, clock: const _FixedClock());

Future<void> _pump(
  WidgetTester tester, {
  ProductFormStore? store,
  String? productId,
  IdGenerator? ids,
  bool online = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 1100));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        networkOnlineProvider.overrideWith((ref) => Stream.value(online)),
        outboxSummaryProvider.overrideWith(
          (ref) => Stream.value(
            OutboxSummary(waiting: online ? 2 : 1, needsReview: 0),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: ProductFormPage(
          key: ValueKey('${productId ?? 'new'}-${identityHashCode(store)}'),
          productId: productId,
          store: store,
          ids: ids,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _enterPrice(WidgetTester tester, String value) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(ProductFormPage.priceKey),
      matching: find.byType(EditableText),
    ),
    value,
  );
  await tester.pump();
}

Future<void> _enterName(WidgetTester tester, String value) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(ProductFormPage.nameFieldKey),
      matching: find.byType(EditableText),
    ),
    value,
  );
  await tester.pump();
}

Future<void> _enterBarcode(WidgetTester tester, String value) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(ProductFormPage.barcodeFieldKey),
      matching: find.byType(EditableText),
    ),
    value,
  );
  await tester.pump();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(ProductFormPage.saveButtonKey));
  await tester.tap(find.byKey(ProductFormPage.saveButtonKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('f17_rules_reject_blank_name_and_bad_price', () {
    final blank = ProductFormRules.validate(
      name: '   ',
      priceVnd: null,
      barcode: '',
      unitLabel: 'phần',
    );
    expect(blank.name, ProductFormRules.nameRequired);
    expect(blank.price, ProductFormRules.priceRequired);
    expect(blank.isValid, isFalse);

    expect(ProductFormRules.priceError(999), ProductFormRules.priceTooSmall);
    expect(ProductFormRules.priceError(1500), ProductFormRules.priceStep);
    expect(ProductFormRules.priceError(1000), isNull);
    expect(ProductFormRules.priceError(45000), isNull);
    expect(ProductFormRules.barcodeError(''), isNull);
    expect(ProductFormRules.barcodeError('12'), ProductFormRules.barcodeFormat);
    expect(
      ProductFormRules.duplicateBarcode('Cơm sườn'),
      'Mã vạch này đã dùng cho «Cơm sườn».',
    );
    expect(ProductFormRules.applyPriceKey(null, '45'), 45);
    expect(ProductFormRules.applyPriceKey(45, '000'), 45000);
    expect(ProductFormRules.applyPriceKey(45000, 'back'), 4500);
    expect(ProductFormRules.applyPriceKey(999999999, '1'), 999999999);
  });

  test('f17_save_reopen_and_block_duplicate_barcode_offline', () async {
    final db = await _openDb();
    final repo = _repo(db);
    await HttpOverrides.runZoned(
      () async {
        await repo.writeProduct(
          id: 'com-suon',
          name: '  Cơm sườn  ',
          unitPriceVnd: 45000,
          unitLabel: 'phần',
          isActive: true,
          barcode: '8930001',
        );
        final again = await repo.readProductForm('com-suon');
        expect(again?.name, 'Cơm sườn');
        expect(again?.unitPriceVnd, 45000);
        expect(again?.unitLabel, 'phần');
        expect(again?.barcode, '8930001');
        expect(again?.isActive, isTrue);

        expect(
          () => repo.writeProduct(
            id: 'tra-da',
            name: 'Trà đá',
            unitPriceVnd: 5000,
            unitLabel: 'ly',
            isActive: true,
            barcode: '8930001',
          ),
          throwsA(
            isA<ProductBarcodeTaken>().having(
              (e) => e.ownerName,
              'ownerName',
              'Cơm sườn',
            ),
          ),
        );
        expect(await repo.readProductForm('tra-da'), isNull);

        await repo.writeProduct(
          id: 'com-suon',
          name: 'Cơm sườn',
          unitPriceVnd: 50000,
          unitLabel: 'phần',
          isActive: true,
          barcode: '8930001',
        );
        expect((await repo.readProductForm('com-suon'))?.unitPriceVnd, 50000);

        await repo.hideProduct('com-suon');
        expect((await repo.readProductForm('com-suon'))?.isActive, isFalse);
        expect(await repo.listForSale(), isEmpty);
      },
      createHttpClient: (_) => throw StateError('F17 không được mở mạng'),
    );
  });

  testWidgets('f17_invalid_shows_field_errors_without_crash', (tester) async {
    final store = _ScriptStore([]);
    await _pump(tester, store: store, ids: _SeqIds());

    expect(find.text(SyncBannerCopy.offline), findsOneWidget);
    final save = tester.widget<FilledButton>(
      find.byKey(ProductFormPage.saveButtonKey),
    );
    expect(
      tester.getSize(find.byKey(ProductFormPage.saveButtonKey)).height,
      AppSpacing.buttonHeightLarge,
    );
    expect(
      save.style?.backgroundColor?.resolve(<WidgetState>{}),
      AppColors.actionOrange,
    );

    await _tapSave(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(ProductFormRules.nameRequired), findsOneWidget);
    expect(find.text(ProductFormRules.priceRequired), findsOneWidget);
    expect(store.saves, 0);

    await _enterName(tester, '   ');
    await _enterName(tester, '   ');
    await _enterPrice(tester, '500');
    await _tapSave(tester);
    expect(find.text(ProductFormRules.priceTooSmall), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _enterPrice(tester, '1500');
    await _tapSave(tester);
    expect(find.text(ProductFormRules.priceStep), findsOneWidget);
    expect(store.saves, 0);
    await _tapSave(tester);
    expect(find.text(ProductFormRules.priceStep), findsOneWidget);
    expect(store.saves, 0);
  });

  testWidgets('f17_save_then_reopen_shows_values', (tester) async {
    final db = await _openDb();
    final store = RepositoryProductFormStore(_repo(db));
    final ids = _SeqIds();
    await _pump(tester, store: store, ids: ids, online: true);

    expect(find.text(SyncBannerCopy.waiting(2, 0)), findsOneWidget);
    await _enterName(tester, '  Trà đá  ');
    await _enterPrice(tester, '5000');
    await tester.tap(find.widgetWithText(ChoiceChip, 'ly'));
    await tester.pump();
    await _enterBarcode(tester, '8938501');
    await _tapSave(tester);

    expect(find.text(ProductFormPage.savedMessage), findsOneWidget);
    final saved = await store.load('prod-1');
    expect(saved?.name, 'Trà đá');
    expect(saved?.unitPriceVnd, 5000);
    expect(saved?.unitLabel, 'ly');
    expect(saved?.barcode, '8938501');

    await _pump(tester, store: store, productId: 'prod-1', ids: ids);
    expect(find.text('Trà đá'), findsWidgets);
    expect(find.text('5.000'), findsOneWidget);
    expect(find.text('8938501'), findsOneWidget);
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'ly')).selected,
      isTrue,
    );
  });

  testWidgets('f17_duplicate_barcode_blocked_with_message', (tester) async {
    final db = await _openDb();
    final repo = _repo(db);
    await repo.writeProduct(
      id: 'com-suon',
      name: 'Cơm sườn',
      unitPriceVnd: 45000,
      unitLabel: 'phần',
      isActive: true,
      barcode: '11112222',
    );
    final store = RepositoryProductFormStore(repo);
    await _pump(tester, store: store, ids: _SeqIds());

    await _enterName(tester, 'Trà đá');
    await _enterPrice(tester, '5000');
    await _enterBarcode(tester, '11112222');
    await _tapSave(tester);

    expect(
      find.text(ProductFormRules.duplicateBarcode('Cơm sườn')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    expect(await repo.readProductForm('prod-1'), isNull);
    expect((await repo.listForSale()).map((p) => p.id), ['com-suon']);
  });

  testWidgets('f17_hide_requires_confirm', (tester) async {
    final db = await _openDb();
    final repo = _repo(db);
    await repo.writeProduct(
      id: 'com-suon',
      name: 'Cơm sườn',
      unitPriceVnd: 45000,
      unitLabel: 'phần',
      isActive: true,
    );
    await _pump(
      tester,
      store: RepositoryProductFormStore(repo),
      productId: 'com-suon',
    );
    await tester.pump();

    expect(find.text('Cơm sườn'), findsWidgets);
    await tester.scrollUntilVisible(
      find.byKey(ProductFormPage.hideButtonKey),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(ProductFormPage.hideButtonKey));
    await tester.pumpAndSettle();
    expect(find.text('Ẩn sản phẩm?'), findsOneWidget);

    await tester.tap(find.byKey(ProductFormPage.hideCancelKey));
    await tester.pumpAndSettle();
    expect((await repo.readProductForm('com-suon'))?.isActive, isTrue);
    expect(await repo.listForSale(), isNotEmpty);

    await tester.scrollUntilVisible(
      find.byKey(ProductFormPage.hideButtonKey),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(ProductFormPage.hideButtonKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ProductFormPage.hideConfirmKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect((await repo.readProductForm('com-suon'))?.isActive, isFalse);
    expect(await repo.listForSale(), isEmpty);
    expect(find.text(ProductFormPage.hiddenMessage), findsOneWidget);
  });

  testWidgets('f17_four_states_loading_empty_error_retry', (tester) async {
    final gate = Completer<ProductFormRecord?>();
    final loading = _ScriptStore([() => gate.future]);
    await _pump(tester, store: loading, productId: 'missing');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(SyncBannerCopy.offline), findsOneWidget);
    gate.complete(null);
    await tester.pump();
    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text(ProductFormPage.emptyTitle), findsOneWidget);

    final failing = _ScriptStore([
      () async => throw StateError('db'),
      () async => const ProductFormRecord(
        id: 'com-suon',
        name: 'Cơm sườn',
        unitPriceVnd: 45000,
        unitLabel: 'phần',
        isActive: true,
        barcode: '8930001',
      ),
    ]);
    await _pump(tester, store: failing, productId: 'com-suon');
    expect(find.byType(ErrorState), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Cơm sườn'), findsWidgets);
    expect(find.text('45.000'), findsOneWidget);
    expect(find.text(ProductFormPage.editTitle), findsOneWidget);
  });
}
