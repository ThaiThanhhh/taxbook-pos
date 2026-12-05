import 'package:dt13_pos/core/db/outbox_summary_provider.dart';
import 'package:dt13_pos/core/network/network_status_provider.dart';
import 'package:dt13_pos/core/ports/outbox_summary.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_theme.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/sync_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpBanner(
  WidgetTester tester, {
  required bool online,
  OutboxSummary? summary,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        networkOnlineProvider.overrideWith((ref) => Stream.value(online)),
        outboxSummaryProvider.overrideWith(
          (ref) => summary == null
              ? const Stream<OutboxSummary>.empty()
              : Stream.value(summary),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: SyncBanner()),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// Semantics label của banner phải bằng đúng câu đang hiện.
void _expectLabel(WidgetTester tester, String text) {
  expect(find.bySemanticsLabel(text), findsOneWidget);
}

void main() {
  testWidgets('f12_banner_copy', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpBanner(
      tester,
      online: true,
      summary: const OutboxSummary(waiting: 2, needsReview: 1),
    );

    expect(find.textContaining('Chờ gửi: 2'), findsOneWidget);
    expect(find.textContaining('1 đơn cần xem'), findsOneWidget);
    final shown = SyncBannerCopy.waiting(2, 1);
    expect(find.text(shown), findsOneWidget);
    _expectLabel(tester, shown);
    // Không chỉ chấm màu: luôn có chữ, cỡ ≥ 16, vùng ≥ 48.
    final text = tester.widget<Text>(find.text(shown));
    expect(text.style!.fontSize, greaterThanOrEqualTo(16));
    expect(
      tester.getSize(find.byType(SyncBanner)).height,
      greaterThanOrEqualTo(AppSpacing.minTapTarget),
    );
    semantics.dispose();
  });

  testWidgets('f12_banner_offline', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpBanner(
      tester,
      online: false,
      summary: const OutboxSummary(waiting: 3, needsReview: 0),
    );

    expect(find.text('Không có mạng. Đơn vẫn lưu trên máy.'), findsOneWidget);
    _expectLabel(tester, SyncBannerCopy.offline);
    expect(find.byType(AlertDialog), findsNothing);
    semantics.dispose();
  });

  testWidgets('f12_banner_all_sent', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpBanner(tester, online: true, summary: OutboxSummary.empty);

    expect(find.text('Đã gửi hết'), findsOneWidget);
    _expectLabel(tester, SyncBannerCopy.allSent);
    semantics.dispose();
  });

  testWidgets('f12_banner_waiting_only', (tester) async {
    await _pumpBanner(
      tester,
      online: true,
      summary: const OutboxSummary(waiting: 4, needsReview: 0),
    );

    expect(find.text('Chờ gửi: 4'), findsOneWidget);
    expect(find.textContaining('cần xem'), findsNothing);
  });

  testWidgets('f12_banner_review_only', (tester) async {
    await _pumpBanner(
      tester,
      online: true,
      summary: const OutboxSummary(waiting: 0, needsReview: 2),
    );

    expect(find.text('2 đơn cần xem'), findsOneWidget);
    expect(find.text('Đã gửi hết'), findsNothing);
  });

  testWidgets('f12_banner_counting_not_claim_sent', (tester) async {
    await _pumpBanner(tester, online: true);

    expect(find.text(SyncBannerCopy.checking), findsOneWidget);
    expect(find.text('Đã gửi hết'), findsNothing);
  });
}
