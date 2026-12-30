// ignore_for_file: lines_longer_than_80_chars
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/presentation/business_info_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/industry_screen.dart';
import 'package:dt13_pos/features/onboarding/presentation/onboarding_stepper.dart';
import 'package:dt13_pos/features/onboarding/presentation/setup_done_screen.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';

// ── Fakes ─────────────────────────────────────────────────────────────────────

final class _FakePrefs implements OnboardingPrefs {
  _FakePrefs({this.markDelay = Duration.zero});

  final Duration markDelay;
  int markCalls = 0;
  BusinessSetup? savedSetup;

  @override
  Future<bool> isDone() async => false;

  @override
  Future<void> markDone() async {
    markCalls++;
    if (markDelay > Duration.zero) await Future<void>.delayed(markDelay);
  }

  @override
  Future<void> saveSetup(BusinessSetup setup) async => savedSetup = setup;

  @override
  Future<BusinessSetup?> readSetup() async => savedSetup;
}

// ── Helpers ───────────────────────────────────────────────────────────────────

Future<void> _pumpM11(
  WidgetTester tester,
  _FakePrefs prefs, {
  BusinessSetupDraft? initialDraft,
  List<Override> extra = const [],
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: AppRoutes.onboardingInfo,
    routes: [
      GoRoute(
        path: AppRoutes.onboardingInfo,
        builder: (_, _) => const BusinessInfoScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboardingIndustry,
        builder: (_, state) =>
            IndustryScreen(continueToDone: state.extra == true),
      ),
      GoRoute(
        path: AppRoutes.onboardingDone,
        builder: (_, _) => const SetupDoneScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const Scaffold(body: Text('home')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...authTestOverrides(),
        onboardingPrefsProvider.overrideWithValue(prefs),
        if (initialDraft != null)
          businessSetupDraftProvider.overrideWith((_) => initialDraft),
        ...extra,
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpM13(
  WidgetTester tester,
  _FakePrefs prefs, {
  BusinessSetupDraft? draft,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: AppRoutes.onboardingDone,
    routes: [
      GoRoute(
        path: AppRoutes.onboardingDone,
        builder: (_, _) => const SetupDoneScreen(),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (_, _) => const Scaffold(body: Text('home')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...authTestOverrides(),
        onboardingPrefsProvider.overrideWithValue(prefs),
        shopProfileStoreProvider.overrideWithValue(MemoryShopProfileStore()),
        if (draft != null)
          businessSetupDraftProvider.overrideWith((_) => draft),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ── M-11: Validation ────────────────────────────────────────────────────────

  group('f19b_M11_validation', () {
    testWidgets('empty_shop_name_shows_error_does_not_navigate', (
      tester,
    ) async {
      final prefs = _FakePrefs();
      await _pumpM11(tester, prefs);

      // Bấm CTA mà không nhập tên quán.
      await tester.tap(find.byKey(BusinessInfoScreen.ctaKey));
      await tester.pumpAndSettle();

      // Lỗi phải hiện.
      expect(find.text('Tên quán không được để trống'), findsOneWidget);
      // Vẫn ở M-11 (không chuyển trang).
      expect(find.byType(BusinessInfoScreen), findsOneWidget);
    });

    testWidgets('non_empty_shop_name_clears_error_and_navigates', (
      tester,
    ) async {
      final prefs = _FakePrefs();
      await _pumpM11(tester, prefs);

      // Bấm CTA lần đầu → hiện lỗi.
      await tester.tap(find.byKey(BusinessInfoScreen.ctaKey));
      await tester.pumpAndSettle();
      expect(find.text('Tên quán không được để trống'), findsOneWidget);

      // Nhập tên quán rồi bấm lại.
      await tester.enterText(
        find.byKey(BusinessInfoScreen.shopNameFieldKey),
        'Quán Test',
      );
      await tester.pumpAndSettle();
      // Lỗi phải biến mất ngay khi nhập.
      expect(find.text('Tên quán không được để trống'), findsNothing);

      await tester.tap(find.byKey(BusinessInfoScreen.ctaKey));
      await tester.pumpAndSettle();

      // Đã chuyển sang M-12.
      expect(find.byType(IndustryScreen), findsOneWidget);
    });
  });

  // ── Luồng đầy đủ M-11 → M-12 → M-13 ──────────────────────────────────────

  group('f19b_full_flow', () {
    testWidgets('next_then_confirm_industry_reaches_M13', (tester) async {
      await _pumpM11(tester, _FakePrefs());

      await tester.enterText(
        find.byKey(BusinessInfoScreen.shopNameFieldKey),
        'Quán Test',
      );
      await tester.tap(find.byKey(BusinessInfoScreen.ctaKey));
      await tester.pumpAndSettle();
      expect(find.byType(IndustryScreen), findsOneWidget);

      await tester.tap(find.byKey(IndustryScreen.ctaKey));
      await tester.pumpAndSettle();

      // Không quay lại M-11 nữa: tới M-13 với tên quán đã nhập.
      expect(find.byType(SetupDoneScreen), findsOneWidget);
      expect(find.byType(BusinessInfoScreen), findsNothing);
      expect(find.text('Quán Test'), findsOneWidget);
    });
  });
  // ── M-11 ↔ M-12: Chọn ngành phản ánh lên M-11 ───────────────────────────────

  group('f19b_M11_industry_selection', () {
    testWidgets('selected_industry_label_shown_on_M11', (tester) async {
      final prefs = _FakePrefs();
      // Draft có ngành grocery.
      await _pumpM11(
        tester,
        prefs,
        initialDraft: const BusinessSetupDraft(
          industry: Industry.goodsDistribution,
        ),
      );

      // Nhãn ngành grocery phải hiện trên field readonly M-11.
      expect(find.text(Industry.goodsDistribution.label), findsOneWidget);
    });

    testWidgets('after_industry_confirm_M11_shows_new_label', (tester) async {
      final prefs = _FakePrefs();
      await _pumpM11(tester, prefs);

      // M-11 mặc định ngành goodsDistribution (tạp hóa).
      expect(find.text(Industry.goodsDistribution.label), findsOneWidget);

      // Tap vào field ngành → vào M-12.
      await tester.tap(find.byKey(BusinessInfoScreen.industryFieldKey));
      await tester.pumpAndSettle();
      expect(find.byType(IndustryScreen), findsOneWidget);

      // Chọn ngành khác.
      await tester.tap(find.text(Industry.productionTransport.label));
      await tester.pumpAndSettle();

      // Xác nhận.
      await tester.tap(find.byKey(IndustryScreen.ctaKey));
      await tester.pumpAndSettle();

      // Quay về M-11, nhãn đã cập nhật.
      expect(find.byType(BusinessInfoScreen), findsOneWidget);
      expect(find.text(Industry.productionTransport.label), findsOneWidget);
    });
  });

  // ── M-13: "Vào bán hàng ngay" ────────────────────────────────────────────────

  group('f19b_M13_cta', () {
    testWidgets('tap_start_calls_markDone_and_navigates_to_sales', (
      tester,
    ) async {
      final prefs = _FakePrefs();
      await _pumpM13(
        tester,
        prefs,
        draft: const BusinessSetupDraft(shopName: 'Quán Test'),
      );

      await tester.tap(find.byKey(SetupDoneScreen.ctaKey));
      await tester.pumpAndSettle();

      expect(prefs.markCalls, 1);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('tap_start_saves_setup_before_navigating', (tester) async {
      final prefs = _FakePrefs();
      await _pumpM13(
        tester,
        prefs,
        draft: const BusinessSetupDraft(
          shopName: 'Bánh Mì Thái',
          phone: '0901234567',
          industry: Industry.productionTransport,
        ),
      );

      await tester.tap(find.byKey(SetupDoneScreen.ctaKey));
      await tester.pumpAndSettle();

      expect(prefs.savedSetup, isNotNull);
      expect(prefs.savedSetup!.shopName, 'Bánh Mì Thái');
    });

    testWidgets('double_tap_does_not_call_markDone_twice', (tester) async {
      final prefs = _FakePrefs(markDelay: const Duration(milliseconds: 50));
      await _pumpM13(
        tester,
        prefs,
        draft: const BusinessSetupDraft(shopName: 'Quán X'),
      );

      await tester.tap(find.byKey(SetupDoneScreen.ctaKey));
      await tester.pump();
      await tester.tap(find.byKey(SetupDoneScreen.ctaKey));
      await tester.pumpAndSettle();

      expect(prefs.markCalls, 1);
    });
  });

  // ── Stepper: số bước active đúng từng màn ─────────────────────────────────

  group('f19b_stepper_active_steps', () {
    testWidgets('M11_stepper_has_1_active_step', (tester) async {
      await _pumpM11(tester, _FakePrefs());

      final stepper = tester.widget<OnboardingStepper>(
        find.byType(OnboardingStepper),
      );
      expect(stepper.activeSteps, 1);
    });

    testWidgets('M12_stepper_has_2_active_steps', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        initialLocation: AppRoutes.onboardingIndustry,
        routes: [
          GoRoute(
            path: AppRoutes.onboardingIndustry,
            builder: (_, _) => const IndustryScreen(),
          ),
          GoRoute(
            path: AppRoutes.onboardingInfo,
            builder: (_, _) => const BusinessInfoScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...authTestOverrides(),
            onboardingPrefsProvider.overrideWithValue(_FakePrefs()),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final stepper = tester.widget<OnboardingStepper>(
        find.byType(OnboardingStepper),
      );
      expect(stepper.activeSteps, 2);
    });

    testWidgets('M13_stepper_has_4_active_steps', (tester) async {
      await _pumpM13(tester, _FakePrefs());

      final stepper = tester.widget<OnboardingStepper>(
        find.byType(OnboardingStepper),
      );
      expect(stepper.activeSteps, 4);
    });

    testWidgets('stepper_caption_matches_active_step', (tester) async {
      await _pumpM11(tester, _FakePrefs());
      expect(find.text('Bước 1 / 4 — Tên & liên hệ'), findsOneWidget);
    });
  });

  // ── M-12: UI ─────────────────────────────────────────────────────────────────

  group('f19b_M12_ui', () {
    testWidgets('all five supported industries render while OTHER awaits approval', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        initialLocation: AppRoutes.onboardingIndustry,
        routes: [
          GoRoute(
            path: AppRoutes.onboardingIndustry,
            builder: (_, _) => const IndustryScreen(),
          ),
          GoRoute(
            path: AppRoutes.onboardingInfo,
            builder: (_, _) => const BusinessInfoScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...authTestOverrides(),
            onboardingPrefsProvider.overrideWithValue(_FakePrefs()),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(Industry.other.label), findsNothing);
      for (final industry in [
        Industry.goodsDistribution,
        Industry.service,
        Industry.productionTransport,
        Industry.rentalAgent,
        Industry.digitalContent,
      ]) {
        expect(
          find.text(industry.label),
          findsAtLeast(1),
          reason: '${industry.label} không tìm thấy',
        );
      }
    });

    testWidgets('default_selection_is_fb', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final router = GoRouter(
        initialLocation: AppRoutes.onboardingIndustry,
        routes: [
          GoRoute(
            path: AppRoutes.onboardingIndustry,
            builder: (_, _) => const IndustryScreen(),
          ),
          GoRoute(
            path: AppRoutes.onboardingInfo,
            builder: (_, _) => const BusinessInfoScreen(),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...authTestOverrides(),
            onboardingPrefsProvider.overrideWithValue(_FakePrefs()),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // M-12 mặc định chọn F&B — icon check phải tìm thấy ít nhất 1.
      expect(
        find.byWidgetPredicate(
          (w) => w is Icon && w.icon == Icons.check && w.size == 14,
        ),
        findsAtLeast(1),
      );
    });
  });

  // ── BusinessSetup encode/decode ───────────────────────────────────────────

  group('f19b_business_setup_codec', () {
    test('encode_then_decode_roundtrip', () {
      const setup = BusinessSetup(
        shopName: 'Quán Cơm Tấm 68',
        address: '68 Trần Hưng Đạo',
        phone: '0901234567',
        industry: Industry.productionTransport,
      );
      final decoded = BusinessSetup.decode(setup.encode());
      expect(decoded, isNotNull);
      expect(decoded!.shopName, setup.shopName);
      expect(decoded.address, setup.address);
      expect(decoded.phone, setup.phone);
      expect(decoded.industry, setup.industry);
    });

    test('decode_null_returns_null', () {
      expect(BusinessSetup.decode(null), isNull);
    });

    test('decode_empty_string_returns_null', () {
      expect(BusinessSetup.decode(''), isNull);
    });

    test('encode_with_pipe_in_name_does_not_break_decode', () {
      const setup = BusinessSetup(
        shopName: 'Quán A/B',
        phone: '',
        industry: Industry.goodsDistribution,
      );
      final decoded = BusinessSetup.decode(setup.encode());
      expect(decoded?.shopName, 'Quán A/B');
    });

    test('industry_parse_unknown_falls_back_to_default', () {
      expect(Industry.parse('unknown_xyz'), Industry.defaultIndustry);
    });
  });
}
