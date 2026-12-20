import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:dt13_pos/features/settings/presentation/bank/bank_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';

// ── Fakes ─────────────────────────────────────────────────────────────────────

final class _FakeBankStore implements BankSettingsStore {
  _FakeBankStore({BankSettings? initial})
    : _settings = initial ?? const BankSettings();

  BankSettings _settings;
  int saveCalls = 0;

  @override
  Future<BankSettings> load() async => _settings;

  @override
  Future<void> save(BankSettings settings) async {
    saveCalls++;
    _settings = settings;
  }

  @override
  Future<void> markSynced() async {
    _settings = _settings.copyWith(pendingSync: false);
  }
}

// ── Helpers ───────────────────────────────────────────────────────────────────

Future<_FakeBankStore> _pumpBank(
  WidgetTester tester, {
  BankSettings? initial,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final store = _FakeBankStore(initial: initial);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...authTestOverrides(),
        bankSettingsStoreProvider.overrideWithValue(store),
        shopProfileStoreProvider.overrideWithValue(MemoryShopProfileStore()),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const BankScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

Finder _field(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(EditableText));

String _fieldText(WidgetTester tester, Key key) =>
    tester.widget<EditableText>(_field(key)).controller.text;

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  // F10-S1: mặc định rỗng, không seed số mẫu
  testWidgets('f10_bank_default_empty', (tester) async {
    await _pumpBank(tester);

    expect(find.text('Chọn ngân hàng'), findsOneWidget);
    expect(_fieldText(tester, BankScreen.accountKey), isEmpty);
    expect(_fieldText(tester, BankScreen.nameKey), isEmpty);
    expect(find.byKey(BankScreen.qrKey), findsOneWidget);
  });

  // F10-S2: load giá trị từ store và điền vào form
  testWidgets('f10_bank_loads_existing_values', (tester) async {
    await _pumpBank(
      tester,
      initial: const BankSettings(
        bankBin: '970436',
        accountNumber: '1234567890',
        accountName: 'NGUYEN VAN A',
      ),
    );

    expect(find.textContaining('Vietcombank'), findsOneWidget);
    expect(_fieldText(tester, BankScreen.accountKey), '1234567890');
    expect(_fieldText(tester, BankScreen.nameKey), 'NGUYEN VAN A');
  });

  // F10-S3: nút Lưu disabled khi chưa thay đổi gì
  testWidgets('f10_bank_save_disabled_when_not_dirty', (tester) async {
    await _pumpBank(
      tester,
      initial: const BankSettings(
        bankBin: '970436',
        accountNumber: '1234567890',
        accountName: 'NGUYEN VAN A',
      ),
    );

    final btn = tester.widget<PrimaryButton>(find.byKey(BankScreen.saveKey));
    expect(btn.onPressed, isNull);

    await tester.enterText(_field(BankScreen.accountKey), '1234567890');
    await tester.pump();
    final btn2 = tester.widget<PrimaryButton>(find.byKey(BankScreen.saveKey));
    expect(btn2.onPressed, isNull, reason: 'giá trị chưa đổi');
  });

  // F10-S4: gõ vào field → nút Lưu enabled
  testWidgets('f10_bank_save_enabled_after_edit', (tester) async {
    await _pumpBank(tester);

    await tester.enterText(_field(BankScreen.accountKey), '1234567890');
    await tester.pump();

    final btn = tester.widget<PrimaryButton>(find.byKey(BankScreen.saveKey));
    expect(btn.onPressed, isNotNull);
  });

  // F10-S5: bấm Lưu → store.save được gọi, cờ pendingSync bật
  testWidgets('f10_bank_save_persists_values', (tester) async {
    final store = await _pumpBank(tester);

    await tester.enterText(_field(BankScreen.accountKey), '1234567890');
    await tester.enterText(_field(BankScreen.nameKey), 'NGUYEN VAN A');
    await tester.pump();

    await tester.ensureVisible(find.byKey(BankScreen.saveKey));
    await tester.pump();
    await tester.tap(find.byKey(BankScreen.saveKey));
    await tester.pumpAndSettle();

    expect(store.saveCalls, 1);
    expect(store._settings.accountNumber, '1234567890');
    expect(store._settings.accountName, 'NGUYEN VAN A');
    expect(store._settings.pendingSync, isTrue);
    expect(find.textContaining('Đã lưu'), findsOneWidget);
  });

  // F10-S6: chọn ngân hàng từ bottom sheet có ô tìm kiếm
  testWidgets('f10_bank_pick_from_sheet', (tester) async {
    await _pumpBank(tester);

    await tester.tap(find.text('Chọn ngân hàng'));
    await tester.pumpAndSettle();

    expect(find.text('Chọn ngân hàng'), findsAtLeast(1));
    await tester.enterText(find.byType(TextField).first, 'vietcom');
    await tester.pump();

    await tester.tap(find.textContaining('Vietcombank').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('Vietcombank'), findsAtLeast(1));
  });
}
