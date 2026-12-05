import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/payment/presentation/payment_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// ── Helpers ──────────────────────────────────────────────────────────────────

final class _FixedClock implements Clock {
  _FixedClock(this._now);
  final DateTime _now;
  @override
  DateTime nowUtc() => _now;
}

/// Bơm PaymentScreen vào cây widget với clock cố định.
/// [request] null mô phỏng thiếu extra.
/// [onResult] nhận PaymentResult khi màn pop.
Future<void> _pump(
  WidgetTester tester, {
  CheckoutRequest? request,
  Clock? clock,
  void Function(PaymentResult? result)? onResult,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final effectiveClock =
      clock ?? _FixedClock(DateTime.utc(2026, 11, 13, 4, 0, 0));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [clockProvider.overrideWithValue(effectiveClock)],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                final result = await Navigator.of(context).push<PaymentResult>(
                  MaterialPageRoute(
                    builder: (_) => ProviderScope(
                      overrides: [
                        clockProvider.overrideWithValue(effectiveClock),
                      ],
                      child: PaymentScreen(request: request),
                    ),
                  ),
                );
                onResult?.call(result);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Gõ tiền vào ô Khách đưa (xóa rồi nhập mới).
Future<void> _enterTender(WidgetTester tester, String text) async {
  final field = find.descendant(
    of: find.byKey(PaymentScreen.tenderFieldKey),
    matching: find.byType(EditableText),
  );
  await tester.enterText(field, text);
  await tester.pump();
}

Finder get _confirmButton =>
    find.widgetWithText(FilledButton, PaymentScreen.confirmLabel);

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  // F09-1: Thiếu extra → ErrorState, không crash
  testWidgets('f09_no_extra_shows_error_state', (tester) async {
    await _pump(tester, request: null);
    expect(find.byType(ErrorState), findsOneWidget);
    expect(find.text(PaymentScreen.noAmountMessage), findsOneWidget);
    // Nút xác nhận không hiện
    expect(find.byKey(PaymentScreen.confirmButtonKey), findsNothing);
  });

  // F09-2: Màn hiện số tiền phải thu
  testWidgets('f09_shows_due_amount', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 2),
    );
    expect(find.textContaining('45.000'), findsWidgets);
    expect(find.textContaining(MoneyFormat.symbol), findsWidgets);
  });

  // F09-3: Ô trống → nút disabled
  testWidgets('f09_empty_tender_disables_button', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
    );
    // Ô chưa nhập gì
    expect(
      tester.widget<FilledButton>(_confirmButton).onPressed,
      isNull,
    );
  });

  // F09-4: Nhập thiếu → hiện 'Còn thiếu', không chỉ đổi màu, nút disabled
  testWidgets('f09_short_shows_text_not_just_color', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
    );
    await _enterTender(tester, '40000');
    expect(
      find.textContaining(PaymentScreen.shortPrefix),
      findsOneWidget,
    );
    expect(find.textContaining('5.000'), findsWidgets);
    expect(
      tester.widget<FilledButton>(_confirmButton).onPressed,
      isNull,
    );
  });

  // F09-5: Nhập đủ → hiện 'Tiền thối 0 ₫', nút enabled
  testWidgets('f09_exact_tender_shows_change_zero_enables_button', (
    tester,
  ) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
    );
    await _enterTender(tester, '45000');
    expect(find.text(PaymentScreen.changeLabel), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_confirmButton).onPressed,
      isNotNull,
    );
  });

  // F09-6: Nhập thừa → hiện tiền thối đúng
  testWidgets('f09_over_tender_shows_correct_change', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
    );
    await _enterTender(tester, '50000');
    expect(find.text(PaymentScreen.changeLabel), findsOneWidget);
    expect(find.textContaining('5.000'), findsWidgets);
  });

  // F09-7: Nút cao 52
  testWidgets('f09_confirm_button_height_52', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
    );
    await _enterTender(tester, '45000');
    final size = tester.getSize(_confirmButton);
    expect(size.height, AppSpacing.buttonHeightLarge);
  });

  // F09-8: f09_double_tap: counter onConfirm = 1 sau hai tap liên tiếp
  testWidgets('f09_double_tap', (tester) async {
    var confirmCount = 0;
    PaymentResult? captured;

    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      onResult: (r) {
        captured = r;
        confirmCount++;
      },
    );
    await _enterTender(tester, '50000');

    // Tap lần 1
    await tester.tap(_confirmButton);
    await tester.pump(); // frame đầu: _confirming = true (hoặc đã pop)
    // Tap lần 2 ngay lập tức
    await tester.tap(_confirmButton, warnIfMissed: false);
    await tester.pumpAndSettle();

    // onConfirm chỉ được gọi đúng 1 lần
    expect(confirmCount, 1);
    expect(captured, isNotNull);
    expect(captured!.method, 'cash');
    expect(captured!.tenderVnd, 50000);
    expect(captured!.changeVnd, 5000);
  });

  // F09-9: paidAt lấy từ clock, không gọi DateTime.now()
  testWidgets('f09_paid_at_from_clock', (tester) async {
    final fixedTime = DateTime.utc(2026, 11, 13, 4, 30, 0);
    PaymentResult? result;

    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      clock: _FixedClock(fixedTime),
      onResult: (r) => result = r,
    );
    await _enterTender(tester, '45000');
    await tester.tap(_confirmButton);
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.paidAt, fixedTime);
  });

  // F09-10: 0 đồng chỉ khi người dùng gõ '0'
  testWidgets('f09_zero_tender_only_when_user_types_zero', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
    );
    // Ô trống → không phải 0, nút disabled
    expect(
      tester.widget<FilledButton>(_confirmButton).onPressed,
      isNull,
    );
    // Gõ '0' → khách đưa 0, hiện 'Còn thiếu'
    await _enterTender(tester, '0');
    expect(find.textContaining(PaymentScreen.shortPrefix), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_confirmButton).onPressed,
      isNull,
    );
  });

  // F09-11: PaymentResult.method = 'cash'
  testWidgets('f09_result_method_is_cash', (tester) async {
    PaymentResult? result;
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 100000, itemCount: 3),
      onResult: (r) => result = r,
    );
    await _enterTender(tester, '100000');
    await tester.tap(_confirmButton);
    await tester.pumpAndSettle();

    expect(result!.method, 'cash');
    expect(result!.tenderVnd, 100000);
    expect(result!.changeVnd, 0);
  });
}
