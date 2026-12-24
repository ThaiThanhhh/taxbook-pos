import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Cùng cách bọc như Dt13App.builder: chạm vùng trống → bỏ focus (ẩn bàn phím).
void main() {
  Widget app(VoidCallback onButton) => MaterialApp(
    builder: (context, child) => GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: child,
    ),
    home: Scaffold(
      body: Column(
        children: [
          const TextField(key: ValueKey('input')),
          TextButton(onPressed: onButton, child: const Text('Nút')),
          const Expanded(child: SizedBox.expand(key: ValueKey('blank'))),
        ],
      ),
    ),
  );

  bool focused(WidgetTester tester) => tester
      .state<EditableTextState>(find.byType(EditableText))
      .widget
      .focusNode
      .hasFocus;

  testWidgets('chạm vùng trống → mất focus ô nhập', (tester) async {
    await tester.pumpWidget(app(() {}));
    await tester.tap(find.byKey(const ValueKey('input')));
    await tester.pump();
    expect(focused(tester), isTrue);

    await tester.tap(find.byKey(const ValueKey('blank')));
    await tester.pump();
    expect(focused(tester), isFalse);
  });

  testWidgets('chạm nút vẫn bấm được', (tester) async {
    var taps = 0;
    await tester.pumpWidget(app(() => taps++));
    await tester.tap(find.text('Nút'));
    expect(taps, 1);
  });

  testWidgets('chạm vào chính ô nhập không làm mất focus', (tester) async {
    await tester.pumpWidget(app(() {}));
    await tester.tap(find.byKey(const ValueKey('input')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('input')));
    await tester.pump();
    expect(focused(tester), isTrue);
  });
}
