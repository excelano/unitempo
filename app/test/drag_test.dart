// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';

/// Where [utc] o'clock sits in the Wed 11 column of the week view.
Offset _at(WidgetTester tester, String utc, {double down = 0}) {
  final hour = find
      .text(utc)
      .evaluate()
      .map((e) {
        final box = e.renderObject! as RenderBox;
        return box.localToGlobal(Offset.zero);
      })
      .reduce((a, b) => a.dx < b.dx ? a : b);
  return Offset(tester.getCenter(find.text('Wed 11')).dx, hour.dy + down);
}

void main() {
  testWidgets('dragging with the mouse opens the editor with that start and '
      'length', (tester) async {
    await pumpApp(tester);
    final gesture = await tester.startGesture(
      _at(tester, '09:00', down: 5),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 40));
    await gesture.moveBy(const Offset(0, 40));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('2026-03-11T09:00Z'), findsOneWidget);
    expect(find.text('90 min'), findsOneWidget);
  });

  testWidgets('the slots are highlighted while dragging', (tester) async {
    await pumpApp(tester);
    final gesture = await tester.startGesture(
      _at(tester, '09:00', down: 5),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 20));
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(find.text('09:00–10:30'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('09:00–10:30'), findsNothing);
  });

  testWidgets('on touch a long press starts the drag', (tester) async {
    await pumpApp(tester);
    final gesture = await tester.startGesture(_at(tester, '09:00', down: 5));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, 50));
    await gesture.moveBy(const Offset(0, 60));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('2026-03-11T09:00Z'), findsOneWidget);
    expect(find.text('120 min'), findsOneWidget);
  });

  testWidgets('a touch swipe still scrolls the hours', (tester) async {
    await pumpApp(tester);
    final before = _at(tester, '12:00').dy;
    await tester.dragFrom(_at(tester, '12:00', down: 5), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Title'), findsNothing);
    expect(_at(tester, '12:00').dy, lessThan(before - 100));
  });

  testWidgets('a tap still opens the editor for the default hour', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tapAt(_at(tester, '09:00', down: 5));
    await tester.pumpAndSettle();
    expect(find.text('2026-03-11T09:00Z'), findsOneWidget);
    expect(find.text('60 min'), findsOneWidget);
  });
}
