import 'package:dt13_pos/core/ports/checkout_port.dart';
import 'package:dt13_pos/core/ports/clock.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/features/payment/presentation/payment_screen.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

// ── Fakes ─────────────────────────────────────────────────────────────────────

final class _FixedClock implements Clock {
  @override
  DateTime nowUtc() => DateTime.utc(2026, 11, 13, 4, 0, 0);
}

final class _FakeBankStore implements BankSettingsStore {
  _FakeBankStore(this._settings);
  BankSettings _settings;

  @override
  Future<BankSettings> load() async => _settings;

  @override
  Future<void> save(BankSettings settings) async => _settings = settings;

  @override
  Future<void> markSynced() async =>
      _settings = _settings.copyWith(pendingSync: false);
}

// ── Helpers ───────────────────────────────────────────────────────────────────

Future<void> _pump(
  WidgetTester tester, {
  required CheckoutRequest request,
  BankSettings? bankSettings,
  Clock? clock,
  void Function(PaymentResult? r)? onResult,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final effectiveClock = clock ?? _FixedClock();
  final store = _FakeBankStore(bankSettings ?? const BankSettings());

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clockProvider.overrideWithValue(effectiveClock),
        bankSettingsStoreProvider.overrideWithValue(store),
      ],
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
                        bankSettingsStoreProvider.overrideWithValue(store),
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

Finder get _confirmButton =>
    find.widgetWithText(FilledButton, PaymentScreen.confirmLabel);

/// PNG 1×1 hợp lệ, đủ để Image.memory vẽ trong test.
const _ownerQr =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

BankSettings _withOwnerQr() => const BankSettings(
  bankBin: '970415',
  accountNumber: '1234567890',
  accountName: 'NGUYEN VAN A',
  qrImageBase64: _ownerQr,
);

Future<void> _switchToQr(WidgetTester tester) async {
  await tester.tap(find.byKey(PaymentScreen.tabQrKey));
  await tester.pumpAndSettle();
}

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  // F10-1: missing bin → không có widget QR
  testWidgets('f10_missing_bin_no_qr_widget', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      bankSettings: const BankSettings(
        bankBin: '',
        accountNumber: '1234567890',
        accountName: 'Nguyen Van A',
      ),
    );
    await _switchToQr(tester);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.byKey(PaymentScreen.qrViewKey), findsNothing);
    expect(find.text(PaymentScreen.noAccountMessage), findsOneWidget);
    expect(tester.widget<FilledButton>(_confirmButton).onPressed, isNull);
  });

  // F10-2: missing account_number → không có QR
  testWidgets('f10_missing_account_number_no_qr', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      bankSettings: const BankSettings(
        bankBin: '970415',
        accountNumber: '',
        accountName: 'Nguyen Van A',
      ),
    );
    await _switchToQr(tester);
    expect(find.byType(QrImageView), findsNothing);
  });

  // Đủ số tài khoản nhưng chưa tải ảnh QR → không tự sinh mã.
  testWidgets('f10_complete_settings_without_image_no_generated_qr', (
    tester,
  ) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      bankSettings: const BankSettings(
        bankBin: '970415',
        accountNumber: '1234567890',
        accountName: 'Nguyen Van A',
      ),
    );
    await _switchToQr(tester);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.byKey(PaymentScreen.qrViewKey), findsNothing);
    expect(find.text(PaymentScreen.noAccountMessage), findsOneWidget);
    expect(tester.widget<FilledButton>(_confirmButton).onPressed, isNull);
  });

  // Có ảnh QR chủ hộ → hiện ảnh, không widget QR tự sinh.
  testWidgets('f10_owner_qr_image_shown', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      bankSettings: _withOwnerQr(),
    );
    await _switchToQr(tester);
    expect(find.byType(QrImageView), findsNothing);
    expect(find.byKey(PaymentScreen.qrViewKey), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text(PaymentScreen.qrHint), findsOneWidget);
  });

  // F10-5: nút Đã nhận tiền trên tab QR enabled khi có payload
  testWidgets('f10_confirm_button_enabled_on_qr_tab', (tester) async {
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      bankSettings: _withOwnerQr(),
    );
    await _switchToQr(tester);
    expect(tester.widget<FilledButton>(_confirmButton).onPressed, isNotNull);
  });

  // F10-6: tab QR, bấm Đã nhận tiền → PaymentResult.method = 'bank_qr'
  testWidgets('f10_qr_confirm_returns_bank_qr_method', (tester) async {
    PaymentResult? result;
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      bankSettings: _withOwnerQr(),
      onResult: (r) => result = r,
    );
    await _switchToQr(tester);
    await tester.tap(_confirmButton);
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.method, 'bank_qr');
    expect(result!.tenderVnd, 45000);
    expect(result!.changeVnd, 0);
  });

  // F10-7: tab Tiền mặt vẫn hoạt động sau khi thêm tab QR
  testWidgets('f10_cash_tab_still_works', (tester) async {
    PaymentResult? result;
    await _pump(
      tester,
      request: const CheckoutRequest(totalVnd: 45000, itemCount: 1),
      onResult: (r) => result = r,
    );
    // Tab Tiền mặt là mặc định
    final tenderField = find.descendant(
      of: find.byKey(PaymentScreen.tenderFieldKey),
      matching: find.byType(EditableText),
    );
    await tester.enterText(tenderField, '50000');
    await tester.pump();
    await tester.tap(_confirmButton);
    await tester.pumpAndSettle();

    expect(result!.method, 'cash');
    expect(result!.tenderVnd, 50000);
    expect(result!.changeVnd, 5000);
  });

  // F10-8: thiếu extra → ErrorState, không QR
  testWidgets('f10_no_extra_no_qr', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const PaymentScreen(request: null),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(PaymentScreen.noAmountMessage), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
  });
}
