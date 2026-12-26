import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:dt13_pos/features/settings/presentation/profile/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';

Finder _k(String k) => find.byKey(ValueKey<String>(k));

Finder _field(String k) =>
    find.descendant(of: _k(k), matching: find.byType(EditableText));

Future<MemoryShopProfileStore> _pump(
  WidgetTester tester, {
  ShopProfile? stored,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = MemoryShopProfileStore(stored);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...authTestOverrides(),
        shopProfileStoreProvider.overrideWithValue(store),
        onboardingPrefsProvider.overrideWithValue(
          MemoryOnboardingPrefs(done: true),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light(), home: const ProfileScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets(
    'chưa lưu gì: tên chủ hộ lấy từ tài khoản, SĐT hiện số tài khoản',
    (tester) async {
      await _pump(tester);
      expect(find.text('Thông tin cá nhân'), findsOneWidget);
      final owner = tester
          .widget<EditableText>(_field('profile-owner'))
          .controller
          .text;
      expect(owner, 'Chị Lan');
      expect(find.text('0901234567'), findsOneWidget);
      expect(find.text('Đổi'), findsOneWidget);
    },
  );

  testWidgets('hiện thông tin đã lưu kèm mã số thuế', (tester) async {
    await _pump(
      tester,
      stored: const ShopProfile(
        shopName: 'Quán Cô Ba',
        ownerName: 'Nguyễn Thị Ba',
        address: '12 Lê Lợi, Q1',
        taxCode: '0312345678',
      ),
    );
    expect(
      tester.widget<EditableText>(_field('profile-shop')).controller.text,
      'Quán Cô Ba',
    );
    expect(
      tester.widget<EditableText>(_field('profile-tax')).controller.text,
      '0312345678',
    );
  });

  testWidgets('sửa rồi lưu: ghi vào kho với cờ pendingSync', (tester) async {
    final store = await _pump(
      tester,
      stored: const ShopProfile(shopName: 'Quán A', ownerName: 'Lan'),
    );
    await tester.enterText(_field('profile-shop'), 'Quán B');
    await tester.enterText(_field('profile-address'), '5 Nguyễn Huệ');
    await tester.enterText(_field('profile-tax'), '0312345678');
    await tester.pump();

    await tester.ensureVisible(_k('profile-save'));
    await tester.tap(_k('profile-save'));
    await tester.pumpAndSettle();

    final saved = await store.load();
    expect(saved?.shopName, 'Quán B');
    expect(saved?.ownerName, 'Lan');
    expect(saved?.address, '5 Nguyễn Huệ');
    expect(saved?.taxCode, '0312345678');
    expect(saved?.pendingSync, isTrue);
    expect(find.textContaining('Đã lưu'), findsOneWidget);
  });

  testWidgets('mã số thuế sai → nút Lưu khóa và hiện lỗi', (tester) async {
    await _pump(
      tester,
      stored: const ShopProfile(shopName: 'Quán A', ownerName: 'Lan'),
    );
    await tester.enterText(_field('profile-tax'), '123');
    await tester.pump();

    expect(find.text('Mã số thuế gồm 10 hoặc 13 số'), findsOneWidget);
    final btn = tester.widget<FilledButton>(
      find.descendant(
        of: _k('profile-save'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(btn.onPressed, isNull);
  });

  testWidgets('xóa trống tên chủ hộ → nút Lưu khóa', (tester) async {
    await _pump(
      tester,
      stored: const ShopProfile(shopName: 'Quán A', ownerName: 'Lan'),
    );
    await tester.enterText(_field('profile-owner'), '');
    await tester.pump();

    final btn = tester.widget<FilledButton>(
      find.descendant(
        of: _k('profile-save'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(btn.onPressed, isNull);
  });
}
