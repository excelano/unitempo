// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo/ui/views/event_block.dart';
import 'package:unitempo/ui/views/time_grid.dart';

import 'harness.dart';

const _phone = Size(393, 852);

/// The labels on the UTC scale, top to bottom.
List<Finder> _utcLabels(WidgetTester tester) {
  final labels = find.textContaining(RegExp(r'^\d\d:\d\d'));
  final utc = [
    for (var i = 0; i < labels.evaluate().length; i++)
      if (tester.getRect(labels.at(i)).left < 52) labels.at(i),
  ];
  return utc
    ..sort((a, b) => tester.getRect(a).top.compareTo(tester.getRect(b).top));
}

/// The top of [utc] o'clock's label on the UTC scale.
double _y(WidgetTester tester, String utc) =>
    _utcLabels(tester)
        .map((f) => (tester.widget<Text>(f).data!, tester.getRect(f).top))
        .firstWhere((label) => label.$1.startsWith(utc))
        .$2;

/// The spacing of the first two labels on the UTC scale, by the hours
/// between them.
double _hourHeight(WidgetTester tester) {
  final [first, second, ...] = [
    for (final label in _utcLabels(tester))
      (
        int.parse(tester.widget<Text>(label).data!.substring(0, 2)),
        tester.getRect(label).top,
      ),
  ];
  return (second.$2 - first.$2) / ((second.$1 - first.$1) % 24);
}

Rect _viewport(WidgetTester tester) => tester.getRect(
  find
      .descendant(of: find.byType(TimeGrid), matching: find.byType(Scrollable))
      .first,
);

/// Two fingers at [focus], [apart] points from each other, spread or
/// closed to [to] points along [axis].
Future<void> _pinch(
  WidgetTester tester,
  Offset focus, {
  required double apart,
  required double to,
  Offset axis = const Offset(0, 1),
}) async {
  final a = await tester.startGesture(focus - axis * (apart / 2), pointer: 1);
  final b = await tester.startGesture(focus + axis * (apart / 2), pointer: 2);
  for (var step = 1; step <= 4; step++) {
    final move = axis * ((to - apart) / 8);
    await a.moveBy(-move);
    await b.moveBy(move);
    await tester.pump();
  }
  await a.up();
  await b.up();
  await tester.pumpAndSettle();
}

/// Every line of every event block is drawn in full, inside its block.
void _expectTextInsideBlocks(WidgetTester tester) {
  final blocks = find.byType(EventBlock);
  expect(blocks, findsWidgets);
  for (var i = 0; i < blocks.evaluate().length; i++) {
    final block = tester.getRect(blocks.at(i));
    final texts = find.descendant(
      of: blocks.at(i),
      matching: find.byType(RichText),
    );
    for (var t = 0; t < texts.evaluate().length; t++) {
      final paragraph = tester.renderObject<RenderParagraph>(texts.at(t));
      final name = paragraph.text.toPlainText();
      expect(
        paragraph.size.height,
        greaterThanOrEqualTo(
          paragraph.getMaxIntrinsicHeight(paragraph.size.width),
        ),
        reason: '"$name" is cut off',
      );
      expect(
        tester.getRect(texts.at(t)).bottom,
        lessThanOrEqualTo(block.bottom + 0.01),
        reason: '"$name" runs out of $block',
      );
    }
  }
}

void main() {
  testWidgets('spreading two fingers stretches the hours around them', (
    tester,
  ) async {
    final scope = await pumpApp(tester, size: _phone);
    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    expect(_hourHeight(tester), 60);
    final focus = Offset(300, _y(tester, '09:00'));
    await _pinch(tester, focus, apart: 80, to: 160);
    expect(_hourHeight(tester), closeTo(120, 0.5));
    expect(_y(tester, '09:00'), closeTo(focus.dy, 0.5));
    expect(scope.settings.hourHeight, closeTo(120, 0.5));
    expect(find.widgetWithText(TextField, 'Title'), findsNothing);
  });

  testWidgets('the hours pinch in no further than the whole day on screen, '
      'with every label clear of the next', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, size: _phone, localDays: true);
    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    await _pinch(tester, const Offset(300, 500), apart: 300, to: 20);
    expect(_hourHeight(tester) * 24, closeTo(_viewport(tester).height, 0.5));
    final labels = _utcLabels(tester).map(tester.getRect).toList();
    expect(labels.length, greaterThan(3));
    for (var i = 1; i < labels.length; i++) {
      expect(labels[i - 1].bottom, lessThanOrEqualTo(labels[i].top));
    }
    _expectTextInsideBlocks(tester);
  });

  testWidgets('the hours stretch no further than four times their standard', (
    tester,
  ) async {
    await pumpApp(tester, size: _phone);
    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    await _pinch(tester, Offset(300, _y(tester, '09:00')), apart: 20, to: 400);
    expect(_hourHeight(tester), 240);
  });

  testWidgets('a pinch across the week does not page it', (tester) async {
    await pumpApp(tester, size: _phone);
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    await _pinch(
      tester,
      const Offset(250, 500),
      apart: 40,
      to: 200,
      axis: const Offset(1, 0),
    );
    expect(find.textContaining('Week 11'), findsOneWidget);
  });

  testWidgets('Ctrl and the mouse wheel zoom the hours around the pointer', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    final at = Offset(800, _y(tester, '09:00'));
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(at));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(_hourHeight(tester), greaterThan(60));
    expect(_y(tester, '09:00'), closeTo(at.dy, 0.5));
    expect(scope.settings.hourHeight, closeTo(_hourHeight(tester), 0.5));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    await tester.pumpAndSettle();
    expect(_y(tester, '09:00'), lessThan(at.dy));
  });

  testWidgets('a trackpad pinch zooms the hours', (tester) async {
    await pumpApp(tester);
    final at = Offset(800, _y(tester, '09:00'));
    final trackpad = TestPointer(2, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(trackpad.panZoomStart(at));
    await tester.sendEventToBinding(trackpad.panZoomUpdate(at, scale: 1.5));
    await tester.sendEventToBinding(trackpad.panZoomEnd());
    await tester.pumpAndSettle();
    expect(_hourHeight(tester), closeTo(90, 0.5));
  });

  testWidgets('the hours open at the height they were left at', (tester) async {
    await pumpApp(tester, size: _phone, settings: Settings()..hourHeight = 100);
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    expect(_hourHeight(tester), 100);
  });

  testWidgets('a short event keeps its text inside its block on a phone with '
      'large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, size: _phone, settings: Settings()..hourHeight = 40);
    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(find.textContaining('Call with Carlos'), findsOneWidget);
    _expectTextInsideBlocks(tester);
  });
}
