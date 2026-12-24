// Kiểm đồng bộ tên quán giữa shopProfileProvider và
// businessProfileNotifierProvider khi người dùng lưu từ ProfileScreen.
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_repository.dart';
import 'package:dt13_pos/features/onboarding/domain/business_profile.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:dt13_pos/features/settings/presentation/profile/profile_screen.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/auth_fakes.dart';

class _MemoryOnboardingRepo implements OnboardingRepository {
  BusinessProfile? saved;
  bool completed = false;

  @override
  Future<BusinessProfile?> getBusinessProfile() async => saved;

  @override
  Future<bool> isOnboardingCompleted() async => completed;

  @override
  Future<void> saveBusinessProfile(BusinessProfile profile) async {
    saved = profile;
  }

  @override
  Future<void> setOnboardingCompleted(bool v) async => completed = v;
}

Finder _field(String k) => find.descendant(
  of: find.byKey(ValueKey<String>(k)),
  matching: find.byType(EditableText),
);

Future<({MemoryShopProfileStore shopStore, _MemoryOnboardingRepo bizRepo})>
_pump(
  WidgetTester tester, {
  ShopProfile? shopStored,
  BusinessProfile? bizStored,
  BusinessSetup? registeredSetup,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final shopStore = MemoryShopProfileStore(shopStored);
  final bizRepo = _MemoryOnboardingRepo()..saved = bizStored;

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...authTestOverrides(),
        shopProfileStoreProvider.overrideWithValue(shopStore),
        onboardingRepositoryProvider.overrideWithValue(bizRepo),
        onboardingPrefsProvider.overrideWithValue(
          MemoryOnboardingPrefs(done: true, setup: registeredSetup),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const ProfileScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (shopStore: shopStore, bizRepo: bizRepo);
}

Future<void> _save(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('profile-save')));
  await tester.tap(find.byKey(const ValueKey('profile-save')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'shopName rỗng + businessProfile có tên → shopProfile hiện tên từ biz',
    (tester) async {
      const biz = BusinessProfile(
        taxCode: '0312345678',
        businessName: 'Quán Hoa Mai',
        primarySector: TaxSector.GOODS_DISTRIBUTION,
        taxMethod: 'PERCENTAGE_OVER_THRESHOLD',
      );
      final r = await _pump(
        tester,
        shopStored: const ShopProfile(shopName: '', ownerName: 'Lan'),
        bizStored: biz,
      );
      await tester.pumpAndSettle();

      final shopField = tester
          .widget<EditableText>(_field('profile-shop'))
          .controller
          .text;
      expect(
        shopField,
        'Quán Hoa Mai',
        reason: 'shopName migrated từ businessProfile.businessName',
      );

      expect(
        (await r.shopStore.load())?.shopName,
        '',
        reason: 'Migration chỉ dùng trong bộ nhớ, không tự ghi storage',
      );
    },
  );

  testWidgets(
    'Lưu tên quán mới → cả shopProfile lẫn businessProfile đều cập nhật',
    (tester) async {
      const biz = BusinessProfile(
        taxCode: '0312345678',
        businessName: 'Quán A',
        primarySector: TaxSector.SERVICE,
        taxMethod: 'PERCENTAGE_OVER_THRESHOLD',
      );
      final r = await _pump(
        tester,
        shopStored: const ShopProfile(shopName: 'Quán A', ownerName: 'Lan'),
        bizStored: biz,
      );

      await tester.enterText(_field('profile-shop'), 'Quán B');
      await tester.pump();
      await _save(tester);

      final savedShop = await r.shopStore.load();
      expect(savedShop?.shopName, 'Quán B');

      expect(
        r.bizRepo.saved?.businessName,
        'Quán B',
        reason: 'businessProfile.businessName đồng bộ với tên quán mới',
      );
      expect(r.bizRepo.saved?.primarySector, TaxSector.SERVICE);
      expect(r.bizRepo.saved?.taxCode, '0312345678');
    },
  );

  testWidgets(
    'Tên quán không đổi → businessProfile KHÔNG bị ghi đè',
    (tester) async {
      const biz = BusinessProfile(
        taxCode: '0312345678',
        businessName: 'Quán C',
        primarySector: TaxSector.GOODS_DISTRIBUTION,
        taxMethod: 'PERCENTAGE_OVER_THRESHOLD',
      );
      final r = await _pump(
        tester,
        shopStored: const ShopProfile(
          shopName: 'Quán C',
          ownerName: 'Lan',
          address: '5 Lê Lợi',
        ),
        bizStored: biz,
      );

      await tester.enterText(_field('profile-address'), '10 Nguyễn Huệ');
      await tester.pump();
      await _save(tester);

      expect(
        r.bizRepo.saved?.businessName,
        'Quán C',
        reason: 'Không gọi saveBusinessProfile khi tên không đổi',
      );
      expect(r.bizRepo.saved?.address, isNull,
          reason: 'Biz profile không đổi gì thêm');
    },
  );

  testWidgets(
    'shopName rỗng + onboarding prefs có tên → shopProfile hiện tên đăng ký',
    (tester) async {
      const setup = BusinessSetup(
        shopName: 'Quán Đăng Ký',
        address: '1 Nguyễn Trãi',
        phone: '0901234567',
        industry: Industry.productionTransport,
      );
      final r = await _pump(
        tester,
        shopStored: const ShopProfile(shopName: '', ownerName: 'Lan'),
        registeredSetup: setup,
      );
      await tester.pumpAndSettle();

      final shopField = tester
          .widget<EditableText>(_field('profile-shop'))
          .controller
          .text;
      expect(
        shopField,
        'Quán Đăng Ký',
        reason: 'shopName migrated từ onboarding prefs (lúc đăng ký)',
      );
      expect(
        (await r.shopStore.load())?.shopName,
        '',
        reason: 'Migration chỉ dùng trong bộ nhớ, không tự ghi storage',
      );
    },
  );
}
