// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/ui/home_page.dart';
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
