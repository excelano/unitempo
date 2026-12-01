// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/ui/home_page.dart';
import 'package:unitempo/ui/views/month_view.dart';
import 'package:unitempo/ui/views/time_grid.dart';

import 'harness.dart';

const _phone = Size(393, 852);

CalendarView _shown(WidgetTester tester) => tester
    .widget<SegmentedButton<CalendarView>>(
      find.byType(SegmentedButton<CalendarView>),
    )
    .selected
    .single;

void main() {
  testWidgets('a phone opens on the day', (tester) async {
    await pumpApp(tester, size: _phone);
    expect(_shown(tester), CalendarView.day);
    expect(find.text('Wed 11 Mar 2026'), findsOneWidget);
  });

  testWidgets('a wider window opens on the week', (tester) async {
    await pumpApp(tester);
    expect(_shown(tester), CalendarView.week);
  });

  testWidgets('a swipe up or down pages the months', (tester) async {
    await pumpApp(tester, size: _phone);
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(MonthView), const Offset(0, -300), 1000);
    await tester.pumpAndSettle();
    expect(find.text('April 2026'), findsOneWidget);
    await tester.fling(find.byType(MonthView), const Offset(0, 300), 1000);
    await tester.fling(find.byType(MonthView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(find.text('February 2026'), findsOneWidget);
  });

  testWidgets('the mouse wheel pages the months, a notch at a time', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final at = tester.getCenter(find.byType(MonthView));
    await tester.sendEventToBinding(mouse.hover(at));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 60)));
    await tester.pumpAndSettle();
    expect(find.text('April 2026'), findsOneWidget);
    for (final dy in [-30.0, -30.0]) {
      await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
      await tester.pumpAndSettle();
    }
    expect(find.text('March 2026'), findsOneWidget);
  });

  testWidgets('a sideways swipe leaves the month', (tester) async {
    await pumpApp(tester, size: _phone);
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(MonthView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('March 2026'), findsOneWidget);
  });

  testWidgets('a sideways swipe pages the days and weeks', (tester) async {
    await pumpApp(tester, size: _phone);
    await tester.fling(find.byType(TimeGrid), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Thu 12 Mar 2026'), findsOneWidget);
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(TimeGrid), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining('Week 10'), findsOneWidget);
  });
}
