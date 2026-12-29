import 'dart:async';

import 'package:dt13_pos/core/widgets/double_back_exit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  group('DoubleBackExit', () {
    Future<List<MethodCall>> pump(WidgetTester tester) async {
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                const DoubleBackExit(child: Scaffold(body: Text('ROOT'))),
            routes: [
              GoRoute(
                path: 'child',
                builder: (_, _) => const Scaffold(body: Text('CHILD')),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      return calls;
    }

    bool exited(List<MethodCall> calls) =>
        calls.any((c) => c.method == 'SystemNavigator.pop');

    testWidgets('bấm back lần 1 chỉ báo, lần 2 mới thoát', (tester) async {
      final calls = await pump(tester);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text(DoubleBackExit.hint), findsOneWidget);
      expect(exited(calls), isFalse);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(exited(calls), isTrue);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('quá thời gian chờ thì lần back sau lại chỉ báo', (
      tester,
    ) async {
      final calls = await pump(tester);

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 3));
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(exited(calls), isFalse);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('màn con (push) back về màn gốc, không thoát', (tester) async {
      final calls = await pump(tester);
      final context = tester.element(find.text('ROOT'));
      unawaited(GoRouter.of(context).push('/child'));
      await tester.pumpAndSettle();
      expect(find.text('CHILD'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('ROOT'), findsOneWidget);
      expect(exited(calls), isFalse);
    });
  });
}
