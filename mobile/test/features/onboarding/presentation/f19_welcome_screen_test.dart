import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_prefs.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/presentation/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../support/auth_fakes.dart';

// ── Fakes ─────────────────────────────────────────────────────────────────────

final class _FakePrefs implements OnboardingPrefs {
  bool done = false;
  int markCalls = 0;

  @override
  Future<bool> isDone() async => done;
  @override
  Future<void> markDone() async => markCalls++;
  @override
  Future<void> saveSetup(BusinessSetup setup) async {}
  @override
  Future<BusinessSetup?> readSetup() async => null;
}

final class _ErrorPrefs implements OnboardingPrefs {
  @override
  Future<bool> isDone() async => false;
  @override
  Future<void> markDone() async => throw StateError('storage error');
  @override
  Future<void> saveSetup(BusinessSetup setup) async {}
  @override
  Future<BusinessSetup?> readSetup() async => null;
}

/// Skip ấn → markDone chậm để kiểm guard _busy.
final class _SlowSkipPrefs implements OnboardingPrefs {
  int markCalls = 0;

  @override
  Future<bool> isDone() async => false;
  @override
  Future<void> markDone() async {
    markCalls++;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  @override
  Future<void> saveSetup(BusinessSetup setup) async {}
  @override
  Future<BusinessSetup?> readSetup() async => null;
}

// ── Helper ────────────────────────────────────────────────────────────────────

/// Pump WelcomeScreen với GoRouter giả.
/// Router bao gồm cả route /onboarding/info để CTA → M-11 không lỗi.
Future<void> _pump(WidgetTester tester, OnboardingPrefs prefs) async {
  await tester.binding.setSurfaceSize(const Size(420, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final router = GoRouter(
    initialLocation: AppRoutes.onboarding,
    routes: [
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const WelcomeScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboardingInfo,
        builder: (_, _) => const Scaffold(body: Text('biz-info')),
      ),
      GoRoute(
        path: AppRoutes.sales,
        builder: (_, _) => const Scaffold(body: Text('sales')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...authTestOverrides(),
        onboardingPrefsProvider.overrideWithValue(prefs),
      ],
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('f19_welcome_screen', () {
    testWidgets('renders_title_description_benefits_cta_skip', (tester) async {
      await _pump(tester, _FakePrefs());

      expect(find.text('Chào mừng bạn!'), findsOneWidget);
      expect(find.textContaining('3 phút thiết lập'), findsOneWidget);
      expect(find.text('Bán được ngay khi mất mạng'), findsOneWidget);
      expect(find.text('Hóa đơn tự cấp số'), findsOneWidget);
      expect(find.text('Thuế tính sẵn, không lo sai'), findsOneWidget);
      expect(find.byKey(WelcomeScreen.ctaKey), findsOneWidget);
      expect(find.byKey(WelcomeScreen.skipKey), findsOneWidget);
    });

    testWidgets('cta_text_is_correct', (tester) async {
      await _pump(tester, _FakePrefs());
      expect(
        find.descendant(
          of: find.byKey(WelcomeScreen.ctaKey),
          matching: find.text('Bắt đầu thiết lập →'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('skip_text_is_correct', (tester) async {
      await _pump(tester, _FakePrefs());
      expect(
        find.descendant(
          of: find.byKey(WelcomeScreen.skipKey),
          matching: find.text('Bỏ qua — tôi tự điền sau'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('cta_height_is_54', (tester) async {
      await _pump(tester, _FakePrefs());
      final size = tester.getSize(find.byKey(WelcomeScreen.ctaKey));
      expect(size.height, greaterThanOrEqualTo(54));
    });

    testWidgets('cta_color_is_actionOrange', (tester) async {
      await _pump(tester, _FakePrefs());
      final btn = tester.widget<FilledButton>(find.byKey(WelcomeScreen.ctaKey));
      expect(
        btn.style?.backgroundColor?.resolve(<WidgetState>{}),
        AppColors.actionOrange,
      );
    });

    // CTA bắt đầu luồng thiết lập, không gọi markDone sớm.
    testWidgets('cta_tap_navigates_to_M11_without_markDone', (tester) async {
      final prefs = _FakePrefs();
      await _pump(tester, prefs);

      await tester.tap(find.byKey(WelcomeScreen.ctaKey));
      await tester.pumpAndSettle();

      expect(prefs.markCalls, 0);
      expect(find.text('biz-info'), findsOneWidget);
    });

    // "Bỏ qua" vẫn gọi markDone rồi thẳng vào /sales.
    testWidgets('skip_tap_calls_markDone_then_navigates_to_sales', (
      tester,
    ) async {
      final prefs = _FakePrefs();
      await _pump(tester, prefs);

      await tester.tap(find.byKey(WelcomeScreen.skipKey));
      await tester.pumpAndSettle();

      expect(prefs.markCalls, 1);
      expect(find.text('sales'), findsOneWidget);
    });

    // Double-tap skip: guard _busy chặn lần 2.
    testWidgets('double_tap_skip_does_not_call_markDone_twice', (tester) async {
      final prefs = _SlowSkipPrefs();
      await _pump(tester, prefs);

      await tester.tap(find.byKey(WelcomeScreen.skipKey));
      await tester.pump(); // frame 1 — _busy = true
      await tester.tap(find.byKey(WelcomeScreen.skipKey)); // ignored
      await tester.pumpAndSettle();

      expect(prefs.markCalls, 1);
    });

    testWidgets('markDone_error_on_skip_still_navigates_to_sales', (
      tester,
    ) async {
      await _pump(tester, _ErrorPrefs());

      await tester.tap(find.byKey(WelcomeScreen.skipKey));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('sales'), findsOneWidget);
    });

    testWidgets('benefit_rows_have_success_check_icon', (tester) async {
      await _pump(tester, _FakePrefs());
      // 3 benefit rows + hero check badge = ≥ 3 check icons
      expect(
        find.byWidgetPredicate((w) => w is Icon && w.icon == Icons.check),
        findsAtLeast(3),
      );
    });

    testWidgets('hero_bubble_text_is_present', (tester) async {
      await _pump(tester, _FakePrefs());
      expect(find.text('Bán là có sổ!'), findsOneWidget);
    });

    testWidgets('skip_tap_target_is_at_least_48', (tester) async {
      await _pump(tester, _FakePrefs());
      final size = tester.getSize(find.byKey(WelcomeScreen.skipKey));
      expect(size.height, greaterThanOrEqualTo(48));
    });
  });
}
