import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/sales/data/cancel_order_provider.dart';
import 'package:dt13_pos/features/sales/data/fake_cancel_order_repository.dart';
import 'package:dt13_pos/features/sales/domain/cancel_order.dart';
import 'package:dt13_pos/features/sales/presentation/cancel_order_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _orderId = 'order-12';
const _temp = 'TT-0012';
const _total = 105000;
const _items = 3;

Future<void> _pumpDialog(
  WidgetTester tester, {
  required FakeCancelOrderRepository repo,
  List<({String orderId, CancelReason reason, String? note})>? markedCalls,
  void Function(bool? result)? onClosed,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        cancelOrderRepositoryProvider.overrideWithValue(repo),
        markOrderCancelledProvider.overrideWithValue(
          ({required orderId, required reason, note}) async {
            markedCalls?.add((orderId: orderId, reason: reason, note: note));
            return true;
          },
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                key: const ValueKey('open-dialog'),
                onPressed: () async {
                  final result = await CancelOrderDialog.show(
                    context,
                    orderId: _orderId,
                    tempNumber: _temp,
                    totalVnd: _total,
                    itemCount: _items,
                  );
                  onClosed?.call(result);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-dialog')));
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('f20_dialog_shows_all_four_reasons', (tester) async {
    final repo = FakeCancelOrderRepository(delay: Duration.zero);
    await _pumpDialog(tester, repo: repo);

    expect(find.text(CancelOrderDialog.title), findsOneWidget);
    expect(
      find.text(
        CancelOrderDialog.subtitle(
          tempNumber: _temp,
          totalVnd: _total,
          itemCount: _items,
        ),
      ),
      findsOneWidget,
    );
    expect(find.text(CancelOrderDialog.reasonLabel), findsOneWidget);
    for (final reason in CancelReason.values) {
      expect(find.text(reason.label), findsOneWidget);
    }
    expect(find.text(CancelOrderDialog.keepLabel), findsOneWidget);
    expect(find.text(CancelOrderDialog.confirmLabel), findsOneWidget);
    expect(find.text(CancelOrderDialog.footnote), findsOneWidget);
    expect(find.text(CancelOrderDialog.noteHint), findsOneWidget);
  });

  testWidgets('f20_default_selection_is_mistake', (tester) async {
    final repo = FakeCancelOrderRepository(delay: Duration.zero);
    await _pumpDialog(tester, repo: repo);

    BoxDecoration deco(String name) {
      final container = tester.widget<Container>(
        find.descendant(
          of: find.byKey(ValueKey('radio-$name')),
          matching: find.byType(Container),
        ).first,
      );
      return container.decoration! as BoxDecoration;
    }

    expect(deco('mistake').color, AppColors.primary);
    expect(deco('mistake').border, isNull);
    for (final name in ['customerRefused', 'wrongQty', 'other']) {
      expect(deco(name).color, AppColors.surface, reason: name);
      expect(deco(name).border, isNotNull, reason: name);
    }

    final mistakeLabel = tester.widget<Text>(
      find.text(CancelReason.mistake.label),
    );
    expect(mistakeLabel.style?.fontWeight, FontWeight.w700);

    // Không đổi lựa chọn → API nhận mistake.
    await tester.tap(find.byKey(const ValueKey('cancel-confirm')));
    await tester.pumpAndSettle();
    expect(repo.calls.single.reason, CancelReason.mistake);
  });

  testWidgets('f20_keep_order_closes_without_calling_api', (tester) async {
    final repo = FakeCancelOrderRepository(delay: Duration.zero);
    bool? closedWith;
    await _pumpDialog(tester, repo: repo, onClosed: (r) => closedWith = r);

    await tester.tap(find.byKey(const ValueKey('cancel-keep')));
    await tester.pumpAndSettle();

    expect(find.byType(CancelOrderDialog), findsNothing);
    expect(repo.calls, isEmpty);
    expect(closedWith, isFalse);
  });

  testWidgets('f20_confirm_calls_repo_with_correct_reason', (tester) async {
    final repo = FakeCancelOrderRepository(delay: Duration.zero);
    await _pumpDialog(tester, repo: repo);

    // Chọn "Sai số lượng" rồi xác nhận.
    await tester.tap(find.text(CancelReason.wrongQty.label));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'ghi chú test');
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('cancel-confirm')));
    await tester.pumpAndSettle();

    expect(repo.calls, hasLength(1));
    final call = repo.calls.single;
    expect(call.orderId, _orderId);
    expect(call.reason, CancelReason.wrongQty);
    expect(call.note, 'ghi chú test');
    expect(find.byType(CancelOrderDialog), findsNothing);
  });

  testWidgets('f20_period_locked_shows_error_snack', (tester) async {
    final repo = FakeCancelOrderRepository(
      delay: Duration.zero,
      onCancel: ({required orderId, required reason, note}) async =>
          const CancelOrderResult.fail(CancelOrderResult.periodLocked),
    );
    bool? closedWith;
    await _pumpDialog(tester, repo: repo, onClosed: (r) => closedWith = r);

    await tester.tap(find.byKey(const ValueKey('cancel-confirm')));
    await tester.pumpAndSettle();

    expect(find.byType(CancelOrderDialog), findsOneWidget);
    expect(find.text(CancelOrderDialog.periodLockedMessage), findsOneWidget);
    expect(closedWith, isNull);
    expect(repo.calls, hasLength(1));
    // Mặc định reason = mistake.
    expect(repo.calls.single.reason, CancelReason.mistake);
  });

  testWidgets('f20_success_pops_dialog_and_refreshes', (tester) async {
    var reloadCount = 0;
    final repo = FakeCancelOrderRepository(delay: Duration.zero);
    bool? closedWith;

    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cancelOrderRepositoryProvider.overrideWithValue(repo),
          markOrderCancelledProvider.overrideWithValue(
            ({required orderId, required reason, note}) async => true,
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (context, ref, _) {
              // Theo dõi invalidate: mark cancelled + pop true = refresh path.
              final cancelled = ref.watch(locallyCancelledOrdersProvider);
              return Scaffold(
                body: Column(
                  children: [
                    Text('cancelled:${cancelled.contains(_orderId)}'),
                    FilledButton(
                      key: const ValueKey('open-dialog'),
                      onPressed: () async {
                        final result = await CancelOrderDialog.show(
                          context,
                          orderId: _orderId,
                          tempNumber: _temp,
                          totalVnd: _total,
                          itemCount: _items,
                        );
                        closedWith = result;
                        if (result == true) reloadCount++;
                      },
                      child: const Text('open'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-dialog')));
    await tester.pumpAndSettle();
    expect(find.text('cancelled:false'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cancel-confirm')));
    await tester.pumpAndSettle();

    expect(find.byType(CancelOrderDialog), findsNothing);
    expect(closedWith, isTrue);
    expect(reloadCount, 1);
    expect(find.text('cancelled:true'), findsOneWidget);
    expect(repo.calls, hasLength(1));
  });
}
