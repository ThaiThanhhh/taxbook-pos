import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:dt13_pos/features/settings/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
}

// ── Keys khớp với widget (không import private) ───────────────────────────────

const _binKey = ValueKey<String>('settings-bank-bin');
const _accountKey = ValueKey<String>('settings-bank-account-number');
const _nameKey = ValueKey<String>('settings-bank-account-name');
const _saveKey = ValueKey<String>('settings-bank-save');

// ── Helpers ───────────────────────────────────────────────────────────────────

Future<_FakeBankStore> _pumpSettings(
  WidgetTester tester, {
  BankSettings? initial,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final store = _FakeBankStore(initial: initial);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [bankSettingsStoreProvider.overrideWithValue(store)],
      child: MaterialApp(theme: AppTheme.light(), home: const SettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

String _fieldText(WidgetTester tester, Key key) => tester
    .widget<EditableText>(
      find.descendant(of: find.byKey(key), matching: find.byType(EditableText)),
    )
    .controller
    .text;

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  // F10-S1: mặc định rỗng, không seed số mẫu
  testWidgets('f10_settings_default_empty', (tester) async {
    await _pumpSettings(tester);

    expect(_fieldText(tester, _binKey), isEmpty);
    expect(_fieldText(tester, _accountKey), isEmpty);
    expect(_fieldText(tester, _nameKey), isEmpty);
  });

  // F10-S2: load giá trị từ store và điền vào form
  testWidgets('f10_settings_loads_existing_values', (tester) async {
    await _pumpSettings(
      tester,
      initial: const BankSettings(
        bankBin: '970415',
        accountNumber: '1234567890',
        accountName: 'Nguyen Van A',
      ),
    );

    expect(_fieldText(tester, _binKey), '970415');
    expect(_fieldText(tester, _accountKey), '1234567890');
    expect(_fieldText(tester, _nameKey), 'Nguyen Van A');
  });

  // F10-S3: nút Lưu disabled khi chưa thay đổi gì
  testWidgets('f10_settings_save_disabled_when_not_dirty', (tester) async {
    await _pumpSettings(tester);
    // PrimaryButton bọc FilledButton trong Semantics+AbsorbPointer; tìm theo key.
    final btn = tester.widget<PrimaryButton>(find.byKey(_saveKey));
    expect(btn.onPressed, isNull);
  });

  // F10-S4: gõ vào field → nút Lưu enabled
  testWidgets('f10_settings_save_enabled_after_edit', (tester) async {
    await _pumpSettings(tester);

    await tester.enterText(
      find.descendant(
        of: find.byKey(_binKey),
        matching: find.byType(EditableText),
      ),
      '970415',
    );
    await tester.pump();

    final btn = tester.widget<PrimaryButton>(find.byKey(_saveKey));
    expect(btn.onPressed, isNotNull);
  });

  // F10-S5: bấm Lưu → store.save được gọi với giá trị đúng
  testWidgets('f10_settings_save_persists_values', (tester) async {
    final store = await _pumpSettings(tester);

    await tester.enterText(
      find.descendant(
        of: find.byKey(_binKey),
        matching: find.byType(EditableText),
      ),
      '970415',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(_accountKey),
        matching: find.byType(EditableText),
      ),
      '1234567890',
    );
    await tester.enterText(
      find.descendant(
        of: find.byKey(_nameKey),
        matching: find.byType(EditableText),
      ),
      'Nguyen Van A',
    );
    await tester.pump();

    await tester.tap(find.byKey(_saveKey));
    await tester.pumpAndSettle();

    expect(store.saveCalls, 1);
    expect(store._settings.bankBin, '970415');
    expect(store._settings.accountNumber, '1234567890');
    expect(store._settings.accountName, 'Nguyen Van A');
  });
}
