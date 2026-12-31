// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/app.dart';
import 'package:unitempo/l10n/app_localizations.dart';
import 'package:unitempo/sample/sample_provider.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/state/kept_list.dart';
import 'package:unitempo/state/locator.dart';
import 'package:unitempo/ui/open_invitation.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo/ui/editor/event_editor_page.dart';
import 'package:unitempo/ui/home_page.dart';
import 'package:unitempo/ui/views/daylight.dart';
import 'package:unitempo/ui/views/event_block.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

Future<void> _newEventAt(WidgetTester tester, String start) async {
  await tester.tap(find.text('New event'));
  await tester.pumpAndSettle();
  await tester.enterText(find.widgetWithText(TextField, 'Start (UTC)'), start);
  await tester.pumpAndSettle();
}

/// Picks [hour]:[minute] with [button]'s time picker, typed in its text mode.
Future<void> _pickLocalTime(
  WidgetTester tester,
  Finder button,
  int hour, [
  int minute = 0,
]) async {
  await tester.tap(button);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Switch to text input mode'));
  await tester.pumpAndSettle();
  final fields = find.descendant(
    of: find.byType(Dialog),
    matching: find.byType(TextField),
  );
  await tester.enterText(fields.at(0), '$hour');
  await tester.enterText(fields.at(1), '$minute');
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a week starts on Sunday in English, Monday in German, or as '
      'set', (tester) async {
    double left(String text) => tester.getTopLeft(find.text(text)).dx;
    final scope = await pumpApp(tester);
    expect(left('Sun 8'), lessThan(left('Mon 9')));
    expect(find.text('Sun 15'), findsNothing);
    expect(find.text('March 2026 · Week 11'), findsOneWidget);
    scope.settings.firstDayOfWeek = DateTime.monday;
    await tester.pumpAndSettle();
    expect(left('Mon 9'), lessThan(left('Sun 15')));
    expect(find.text('Sun 8'), findsNothing);
    await pumpApp(tester, locale: const Locale('de'));
    expect(find.text('So 8'), findsNothing);
    expect(find.text('So 15'), findsOneWidget);
  });

  testWidgets('on a wide window the view switcher sits centred in the title '
      'row', (tester) async {
    double top(Finder f) => tester.getCenter(f).dy;
    await pumpApp(tester, size: const Size(1600, 900));
    final title = find.text('March 2026 · Week 11');
    final switcher = find.byType(SegmentedButton<CalendarView>);
    expect((top(switcher) - top(title)).abs(), lessThan(20));
    expect((tester.getCenter(switcher).dx - 800).abs(), lessThan(2));
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(find.text('March 2026'), findsOneWidget);
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    await pumpApp(tester, size: const Size(800, 900));
    expect(top(switcher), greaterThan(top(title) + 20));
  });

  testWidgets('the centred view switcher never covers a toolbar button, in '
      'either language and with an invitation waiting', (tester) async {
    for (final locale in const [Locale('en'), Locale('de')]) {
      for (var width = 600.0; width <= 1600; width += 8) {
        await pumpApp(
          tester,
          locale: locale,
          size: Size(width, 900),
          pending: MemoryKeptList()
            ..items = [
              'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nMETHOD:REQUEST\r\n'
                  'BEGIN:VEVENT\r\nUID:wide@example\r\nSEQUENCE:0\r\n'
                  'SUMMARY:Roadmap\r\nDTSTART:20260312T150000Z\r\n'
                  'DTEND:20260312T153000Z\r\n'
                  'ORGANIZER:mailto:o@example.com\r\n'
                  'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:me@example.com\r\n'
                  'END:VEVENT\r\nEND:VCALENDAR\r\n',
            ],
        );
        final switcher = tester.getRect(
          find.byType(SegmentedButton<CalendarView>),
        );
        final bar = find.byType(AppBar);
        final title = tester.getRect(
          find.descendant(of: bar, matching: find.textContaining('2026')).first,
        );
        if (switcher.center.dy > title.bottom) continue;
        final buttons = find.descendant(
          of: bar,
          matching: find.byWidgetPredicate(
            (w) => w is IconButton || w is TextButton,
          ),
        );
        final inSwitcher = find
            .descendant(
              of: find.byType(SegmentedButton<CalendarView>),
              matching: find.byType(TextButton),
            )
            .evaluate()
            .toSet();
        for (final button in buttons.evaluate()) {
          if (inSwitcher.contains(button)) continue;
          final rect = tester.getRect(find.byWidget(button.widget));
          expect(
            switcher.overlaps(rect),
            isFalse,
            reason: '$locale at $width wide: switcher $switcher, button $rect',
          );
        }
        expect(
          switcher.overlaps(title),
          isFalse,
          reason: '$locale at $width wide: switcher $switcher, title $title',
        );
      }
    }
  });

  testWidgets('the grid draws daylight only with the setting on', (
    tester,
  ) async {
    final daylight = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is DaylightPainter,
    );
    await pumpApp(tester);
    expect(daylight, findsNothing);

    await pumpApp(
      tester,
      settings: Settings()
        ..daylight = true
        ..place = const Place(29.76, -95.37),
    );
    expect(daylight, findsNWidgets(7));
  });

  testWidgets('local times can be switched off', (tester) async {
    final scope = await pumpApp(tester);
    expect(find.text('CDT'), findsOneWidget);
    expect(find.text('Now 12:00 UTC · CDT Wed 07:00'), findsOneWidget);
    scope.settings.showLocalTime = false;
    await tester.pumpAndSettle();
    expect(find.text('CDT'), findsNothing);
    expect(find.text('19:00 −1d'), findsNothing);
    expect(find.text('Now 12:00 UTC'), findsOneWidget);
    await tester.tap(find.text('Lunch with Lena'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CDT'), findsNothing);
  });

  testWidgets('week view shows UTC days, events and the local scale', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('March 2026 · Week 11'), findsOneWidget);
    expect(find.text('Mon 9'), findsOneWidget);
    expect(find.text('Lunch with Lena'), findsOneWidget);
    expect(find.text('19:00 −1d'), findsOneWidget);
    expect(find.text('CDT'), findsOneWidget);
  });

  testWidgets('the top bar keeps the surface shade while the week scrolls', (
    tester,
  ) async {
    await pumpApp(tester);
    final bar = find.byType(AppBar);
    final surface = Theme.of(tester.element(bar)).colorScheme.surface;
    await tester.drag(find.text('Lunch with Lena'), const Offset(0, -300));
    await tester.pumpAndSettle();
    final material = tester.widget<Material>(
      find.descendant(of: bar, matching: find.byType(Material)).first,
    );
    expect((material.color, material.elevation), (surface, 0.0));
  });

  testWidgets('with local days the week follows Chicago\'s dates and the UTC '
      'scale starts at local midnight', (tester) async {
    await pumpApp(tester, localDays: true);
    expect(find.text('Wed 11'), findsOneWidget);
    expect(find.text('05:00'), findsNWidgets(2));
    expect(find.text('00:00 +1d'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('23:00'), findsNWidgets(2));
    expect(find.textContaining('−1d'), findsNothing);
    expect(find.text('Release window'), findsOneWidget);
    final column = tester.getCenter(find.text('Wed 11')).dx;
    final row = tester.getTopLeft(find.text('06:00').last).dy;
    await tester.tapAt(Offset(column, row + 10));
    await tester.pumpAndSettle();
    expect(find.text('Wednesday, March 11 · 11:00 UTC'), findsWidgets);
  });

  testWidgets('with local days an evening call is on its Chicago date in '
      'month and agenda', (tester) async {
    final scope = await pumpApp(tester, localDays: true);
    double y(Finder f) => tester.getCenter(f).dy;
    final wednesday = find.text(
      formatLongDate(DateTime.utc(2026, 3, 11), year: true),
    );
    final thursday = find.text(
      formatLongDate(DateTime.utc(2026, 3, 12), year: true),
    );
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(y(find.text('Call with Carlos')), greaterThan(y(wednesday)));
    expect(y(find.text('Call with Carlos')), lessThan(y(thursday)));
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    final cell = tester.getTopLeft(find.text('11').first).dx;
    final chip = tester.getTopLeft(find.textContaining('Call with Carlos')).dx;
    expect((chip - cell).abs(), lessThan(20));
    scope.settings.localDays = false;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(y(find.text('Call with Carlos')), greaterThan(y(thursday)));
  });

  testWidgets('an all-day event keeps its date with local days', (
    tester,
  ) async {
    final holiday = CalendarEvent(
      providerId: 'home/holiday',
      accountId: 'me@example.com',
      calendarId: 'home',
      title: 'Holiday',
      startUtc: DateTime.utc(2026, 3, 12),
      endUtc: DateTime.utc(2026, 3, 13),
      allDay: true,
      userIsOrganizer: true,
    );
    await pumpApp(
      tester,
      store: CalendarStore([
        _Events([holiday]),
      ]),
      localDays: true,
    );
    expect(
      (tester.getCenter(find.text('Holiday')).dx -
              tester.getCenter(find.text('Thu 12')).dx)
          .abs(),
      lessThan(40),
    );
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(
      (tester.getTopLeft(find.textContaining('Holiday')).dx -
              tester.getTopLeft(find.text('12')).dx)
          .abs(),
      lessThan(20),
    );
  });

  testWidgets('with local days an evening event after midnight UTC stays '
      'under its own day, above the next day\'s all-day events', (
    tester,
  ) async {
    CalendarEvent event(
      String title,
      DateTime start,
      DateTime end, {
      bool allDay = false,
    }) => CalendarEvent(
      providerId: 'home/$title',
      accountId: 'me@example.com',
      calendarId: 'home',
      title: title,
      startUtc: start,
      endUtc: end,
      allDay: allDay,
      userIsOrganizer: true,
    );
    await pumpApp(
      tester,
      store: CalendarStore([
        _Events([
          event(
            'Holiday',
            DateTime.utc(2026, 3, 12),
            DateTime.utc(2026, 3, 13),
            allDay: true,
          ),
          event(
            'Evening call',
            DateTime.utc(2026, 3, 12, 1),
            DateTime.utc(2026, 3, 12, 2),
          ),
        ]),
      ]),
      localDays: true,
    );
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    double y(Finder f) => tester.getCenter(f).dy;
    final wednesday = find.text(
      formatLongDate(DateTime.utc(2026, 3, 11), year: true),
    );
    final thursday = find.text(
      formatLongDate(DateTime.utc(2026, 3, 12), year: true),
    );
    expect(wednesday, findsOneWidget);
    expect(thursday, findsOneWidget);
    expect(y(find.text('Evening call')), greaterThan(y(wednesday)));
    expect(y(find.text('Evening call')), lessThan(y(thursday)));
    expect(y(find.text('Holiday')), greaterThan(y(thursday)));
  });

  testWidgets('turning local days on loads the evening of the last day shown', (
    tester,
  ) async {
    final late = CalendarEvent(
      providerId: 'home/late',
      accountId: 'me@example.com',
      calendarId: 'home',
      title: 'Saturday night',
      startUtc: DateTime.utc(2026, 3, 15, 3),
      endUtc: DateTime.utc(2026, 3, 15, 4),
      userIsOrganizer: true,
    );
    final scope = await pumpApp(
      tester,
      store: CalendarStore([
        _Ranged([late]),
      ]),
    );
    expect(find.text('Saturday night'), findsNothing);
    scope.settings.localDays = true;
    await tester.pumpAndSettle();
    expect(find.text('Saturday night'), findsOneWidget);
  });

  testWidgets('today is the local date in the evening', (tester) async {
    await pumpApp(tester, localDays: true, now: DateTime.utc(2026, 3, 12, 3));
    final style = tester.widget<Text>(find.text('Wed 11')).style;
    expect(style?.fontWeight, FontWeight.bold);
  });

  testWidgets('an account that does not answer is named, and the others '
      'are shown', (tester) async {
    await pumpApp(
      tester,
      store: CalendarStore([_Silent(), SampleProvider(now: testNow)]),
    );
    expect(find.text('Lunch with Lena'), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Couldn't read silent@example.com: no answer within 30 seconds",
      ),
      findsOneWidget,
    );
  });

  testWidgets('the range before and after the one shown are read with it, '
      'in every view', (tester) async {
    final provider = _Asked();
    await pumpApp(tester, store: CalendarStore([provider]));
    (DateTime, DateTime) march(int from, int to) =>
        (DateTime.utc(2026, 3, from), DateTime.utc(2026, 3, to));
    expect(provider.asked, [march(8, 15), march(1, 8), march(15, 22)]);

    provider.asked.clear();
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    expect(provider.asked, [
      (DateTime.utc(2026, 3, 1), DateTime.utc(2026, 4, 12)),
      (DateTime.utc(2026, 2, 1), DateTime.utc(2026, 3, 15)),
      (DateTime.utc(2026, 3, 29), DateTime.utc(2026, 5, 10)),
    ]);

    provider.asked.clear();
    await tester.tap(find.text('Day'));
    await tester.pumpAndSettle();
    expect(provider.asked, [march(11, 12), march(10, 11), march(12, 13)]);

    provider.asked.clear();
    await tester.tap(find.byTooltip('Next (Page Down)'));
    await tester.pumpAndSettle();
    expect(provider.asked, [
      march(12, 13),
      march(13, 14),
    ], reason: 'the day shown is read again, and the day before is read');
  });

  testWidgets('a read that takes a while says Updating under the title, in '
      'place of the time, and a quick one shows nothing', (tester) async {
    final provider = _Asked();
    await pumpApp(tester, store: CalendarStore([provider]));

    provider.gate = Completer<void>();
    await tester.tap(find.byTooltip('Previous (Page Up)'));
    await tester.pump();
    expect(find.text('Updating…'), findsNothing);
    expect(find.textContaining('Now '), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Updating…'), findsOneWidget);
    expect(find.textContaining('Now '), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    provider.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Updating…'), findsNothing);
    expect(find.textContaining('Now '), findsOneWidget);
  });

  testWidgets('every view renders in German', (tester) async {
    await pumpApp(tester, locale: const Locale('de'));
    expect(find.text('März 2026 · KW 11'), findsOneWidget);
    for (final view in ['Tag', 'Monat', 'Agenda', 'Woche']) {
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.text('Neuer Termin'));
    await tester.pumpAndSettle();
    expect(find.text('Zum Ansagen'), findsOneWidget);
  });

  for (final locale in const [Locale('en'), Locale('de')]) {
    testWidgets('every screen fits a phone, in $locale', (tester) async {
      final l = lookupAppLocalizations(locale);
      await pumpApp(tester, locale: locale, size: const Size(411, 915));
      Future<void> back() async {
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
      }

      for (final view in [l.viewDay, l.viewMonth, l.viewAgenda, l.viewWeek]) {
        await tester.tap(find.text(view));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byType(EventBlock).first);
      await tester.pumpAndSettle();
      await back();
      await tester.tap(find.text(l.newEvent));
      await tester.pumpAndSettle();
      await back();
      for (final page in [l.accounts, l.settings]) {
        await tester.tap(find.byTooltip(l.more));
        await tester.pumpAndSettle();
        await tester.tap(find.text(page));
        await tester.pumpAndSettle();
        await back();
      }
    });
  }

  testWidgets('a calendar whose server sends no invitations takes no '
      'attendees', (tester) async {
    await pumpApp(
      tester,
      store: CalendarStore([_Events(const [], canInvite: false)]),
    );
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This calendar\'s server does not send invitations, so events here '
        'have no attendees.',
      ),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(TextField, 'Attendees (optional)'),
      findsNothing,
    );
  });

  testWidgets('a calendar whose server mails a series as one meeting takes '
      'a series without attendees only', (tester) async {
    await pumpApp(
      tester,
      store: CalendarStore([_Events(const [], canInviteToSeries: false)]),
    );
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Plan');
    await tester.enterText(
      find.widgetWithText(TextField, 'Attendees (optional)'),
      'ann@example.com',
    );
    await tester.pumpAndSettle();
    expect(_sendButton(tester).onPressed, isNotNull);
    await tester.tap(find.text('Does not repeat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly').last);
    await tester.pumpAndSettle();
    const why =
        'This calendar\'s server sends invitations to a series as a single '
        'meeting, so a series here cannot have attendees.';
    expect(find.text(why), findsOneWidget);
    expect(_sendButton(tester).onPressed, isNull);
  });

  testWidgets('a hidden calendar leaves the views, the conflict check and '
      'the editor\'s first choice', (tester) async {
    final scope = await pumpApp(
      tester,
      store: CalendarStore([
        _TwoCalendars([
          _event(
            'Family dinner',
            'family',
            testNow.add(const Duration(hours: 1)),
          ),
          _event('Work standup', 'work', testNow.add(const Duration(hours: 3))),
        ]),
      ]),
    );
    expect(find.text('Family dinner'), findsOneWidget);
    await tester.tap(find.byTooltip('Calendars'));
    await tester.pumpAndSettle();
    expect(find.text('me@example.com'), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Family'));
    await tester.pumpAndSettle();
    expect(scope.settings.shows('me@example.com', 'family'), isFalse);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Family dinner'), findsNothing);
    expect(find.text('Work standup'), findsOneWidget);
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    expect(find.text('None in your calendars'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(DropdownButtonFormField<String>),
        matching: find.text('Work'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the editor converts a pasted time and flags the local day', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Start (UTC)'),
      '2026-03-12T19:00-05:00',
    );
    await tester.pumpAndSettle();
    expect(find.text('Friday, March 13 · 00:00 UTC'), findsOneWidget);
    expect(find.text('Thu 19:00'), findsOneWidget);
    expect(find.text('−1d'), findsOneWidget);
  });

  testWidgets('the start field rejects a mismatched weekday', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Start (UTC)'),
      'Thu March 13 2026 15:00',
    );
    await tester.pumpAndSettle();
    expect(find.text('March 13, 2026 is a Friday'), findsOneWidget);
  });

  testWidgets('the editor takes the start as your local time', (tester) async {
    await pumpApp(tester);
    await _newEventAt(tester, '2026-11-27T12:00Z');
    await _pickLocalTime(tester, find.byTooltip('Pick a time in CST'), 18);
    expect(find.text('Saturday, November 28 · 00:00 UTC'), findsOneWidget);
    expect(find.text('2026-11-28T00:00Z'), findsOneWidget);
    expect(find.text('−1d'), findsOneWidget);

    await tester.tap(find.byTooltip('Pick a date in CST'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to input'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      '11/26/2026',
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Friday, November 27 · 00:00 UTC'), findsOneWidget);
  });

  testWidgets('a local time the clocks skip is refused', (tester) async {
    await pumpApp(tester);
    await _newEventAt(tester, '2027-03-14T07:00Z');
    await _pickLocalTime(tester, find.byTooltip('Pick a time in CST'), 2, 30);
    expect(
      find.text(
        '02:30 does not exist that day in CST: the clocks skip an hour',
      ),
      findsOneWidget,
    );
    expect(find.text('Sunday, March 14 · 07:00 UTC'), findsOneWidget);
  });

  testWidgets('both local rows take the start, even with local times off', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    scope.settings.showLocalTime = false;
    await _newEventAt(tester, '2026-11-27T12:00Z');
    expect(find.text('Local time'), findsOneWidget);
    expect(find.byTooltip('Pick a time in CST'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Their city or time zone'),
      'Berlin',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Berlin · Europe/Berlin'));
    await tester.pumpAndSettle();
    await _pickLocalTime(tester, find.byTooltip('Pick a time in Berlin'), 9);
    expect(find.text('Friday, November 27 · 08:00 UTC'), findsOneWidget);
  });

  testWidgets('every view\'s title and the time under it show in full on a '
      'phone, beside the toolbar', (tester) async {
    await pumpApp(tester, size: const Size(393, 852));
    for (final view in ['Day', 'Week', 'Month', 'Agenda']) {
      await tester.tap(find.text(view));
      await tester.pumpAndSettle();
      final lines = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(Text),
      );
      for (final (line, name) in [
        (lines.at(0), 'title'),
        (lines.at(1), 'time'),
      ]) {
        final paragraph = tester.renderObject<RenderParagraph>(line);
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity)),
          reason: '$view $name is cut off',
        );
        expect(
          tester.getRect(line).right,
          lessThanOrEqualTo(tester.getRect(find.byIcon(Icons.search)).left),
          reason: '$view $name runs under the toolbar',
        );
      }
    }
  });

  testWidgets('the week fits a phone with larger text, day numbers in full', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester, size: const Size(393, 852));
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    final header = tester.renderObject<RenderParagraph>(
      find.textContaining('\n11'),
    );
    expect(
      header.size.height,
      greaterThanOrEqualTo(header.getMaxIntrinsicHeight(header.size.width)),
    );
  });

  testWidgets('a busy day in the month stays inside its cell on a phone', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
    await pumpApp(
      tester,
      size: const Size(393, 852),
      store: CalendarStore([
        _Events([
          for (var i = 0; i < 6; i++)
            CalendarEvent(
              providerId: 'home/$i',
              accountId: 'me@example.com',
              calendarId: 'home',
              title: 'Busy $i',
              startUtc: DateTime.utc(2026, 3, 11, 8 + i),
              endUtc: DateTime.utc(2026, 3, 11, 9 + i),
              userIsOrganizer: true,
            ),
        ]),
      ]),
    );
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    final more = find.textContaining('more');
    expect(more, findsOneWidget);
    final cell = find
        .ancestor(
          of: find.textContaining('Busy 0'),
          matching: find.byType(InkWell),
        )
        .at(1);
    expect(
      tester.getRect(more).bottom,
      lessThanOrEqualTo(tester.getRect(cell).bottom),
    );
  });

  testWidgets('their time fits a phone beside its pickers', (tester) async {
    await pumpApp(tester, size: const Size(360, 800));
    await _newEventAt(tester, '2026-11-27T23:00Z');
    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, 'Their city or time zone'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Their city or time zone'),
      'Port-au-Prince',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Port-au-Prince · America/Port-au-Prince'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a save that takes a while says Saving on its button until '
      'the calendar has the event', (tester) async {
    final provider = _SlowSaves();
    await pumpApp(tester, store: CalendarStore([provider]));
    await _newEventAt(tester, '2026-11-27T12:00Z');
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Pickup');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Saving…'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.text('Saving…'),
      ),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );

    provider.gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorPage), findsNothing);
  });

  testWidgets('answering an invitation is read back from the provider', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roadmap review'));
    await tester.pumpAndSettle();
    expect(find.text('Awaiting your answer'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.text('Your answer'), findsOneWidget);
    final roadmap = scope.store.events.firstWhere(
      (e) => e.title == 'Roadmap review',
    );
    expect(roadmap.userResponse, Response.accepted);
  });

  testWidgets('a plain event saves without a preview', (tester) async {
    final scope = await pumpApp(tester);
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Planning');
    await tester.enterText(
      find.widgetWithText(TextField, 'Start (UTC)'),
      '2026-03-12T09:00Z',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(EventEditorPage), findsNothing);
    expect(scope.store.events.map((e) => e.title), contains('Planning'));
  });

  testWidgets('an invitation is sent only after its preview is confirmed', (
    tester,
  ) async {
    final scope = await pumpApp(tester);
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Sync');
    await tester.enterText(
      find.widgetWithText(TextField, 'Start (UTC)'),
      '2026-03-13T15:00Z',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Attendees (optional)'),
      'maria@example.com',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview and send'));
    await tester.pumpAndSettle();
    expect(find.text('Send this invitation?'), findsOneWidget);
    expect(
      find.text(courtesyLine(DateTime.utc(2026, 3, 13, 15))),
      findsOneWidget,
    );
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(scope.store.events.map((e) => e.title), isNot(contains('Sync')));
    await tester.tap(find.text('Preview and send'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(scope.store.events.map((e) => e.title), contains('Sync'));
  });

  testWidgets('the iCloud sign-in fits a phone, in German', (tester) async {
    await pumpApp(
      tester,
      locale: const Locale('de'),
      size: const Size(411, 915),
    );
    await tester.tap(find.byTooltip('Mehr'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Konten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('iCloud-Konto verbinden'));
    await tester.pumpAndSettle();
    expect(find.text('iCloud verbinden'), findsOneWidget);
  });

  testWidgets('Google is off on a phone without Play services', (tester) async {
    final accounts = Accounts(
      secrets: MemorySecretStore(),
      clients: const {},
      openBrowser: (_) async {},
      googlePlay: FakeGooglePlay(isAvailable: false),
    );
    await accounts.load();
    await pumpApp(tester, accounts: accounts);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pumpAndSettle();
    final l = lookupAppLocalizations(const Locale('en'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, l.connectGoogle),
          )
          .onPressed,
      isNull,
    );
    expect(find.text(l.googleNeedsPlayServices), findsOneWidget);
    expect(find.text(l.googleNotConfigured), findsNothing);
  });

  testWidgets('a Play services sign-in does not send the user to a browser', (
    tester,
  ) async {
    final play = FakeGooglePlay()..hold = Completer<void>();
    final accounts = Accounts(
      secrets: MemorySecretStore(),
      clients: const {},
      openBrowser: (_) async => fail('no browser on Play services'),
      googlePlay: play,
    );
    await accounts.load();
    await pumpApp(tester, accounts: accounts);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pumpAndSettle();
    final l = lookupAppLocalizations(const Locale('en'));
    await tester.tap(find.widgetWithText(FilledButton, l.connectGoogle));
    await tester.pump();
    expect(play.calls, ['authorize - prompt=true']);
    expect(find.text(l.finishInBrowser), findsNothing);
    expect(find.widgetWithText(TextButton, l.cancel), findsNothing);
    play
      ..cancelChooser = true
      ..hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, l.connectGoogle),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('an iCloud sign-in iCloud refuses says so and keeps nothing', (
    tester,
  ) async {
    final secrets = MemorySecretStore();
    final accounts = Accounts(
      secrets: secrets,
      clients: const {},
      openBrowser: (_) async {},
      httpClient: MockClient((_) async => http.Response('', 401)),
    );
    await pumpApp(tester, accounts: accounts);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Connect an iCloud account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Apple Account email'),
      'me@icloud.example',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'App-specific password'),
      'abcd-efgh-ijkl-mnop',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Connect'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'iCloud did not accept this Apple Account and app-specific password.',
      ),
      findsOneWidget,
    );
    expect(secrets.values, isEmpty);
  });

  testWidgets('a Google account disconnected while Google cannot be reached '
      'says its access still stands', (tester) async {
    final secrets = MemorySecretStore()
      ..values['accounts'] = jsonEncode([
        {
          'kind': 'google',
          'email': 'me@example.com',
          'tokens': OAuthTokens(
            accessToken: 'a',
            refreshToken: 'r',
            expiresAt: DateTime.utc(2030),
          ).toJson(),
        },
      ]);
    final accounts = Accounts(
      secrets: secrets,
      clients: {
        AccountKind.google: GoogleCalendarProvider.oauthClient(
          clientId: 'id',
          clientSecret: 's',
        ),
      },
      openBrowser: (_) async {},
      httpClient: MockClient((_) async => throw http.ClientException('off')),
    );
    await accounts.load();
    await pumpApp(tester, accounts: accounts);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Disconnect'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Unitempo forgets this account's sign-in and withdraws its access at "
        'Google, which signs this account out of Unitempo on your other '
        'devices too. Your calendar and its events stay as they are.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Disconnect'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(accounts.accounts, isEmpty);
    expect(
      find.text(
        "Google could not be reached, so Unitempo's access to me@example.com "
        'still stands. You can remove it at myaccount.google.com/permissions.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('disconnecting a Microsoft account withdraws nothing, and '
      'the dialog says only that the sign-in is forgotten', (tester) async {
    final secrets = MemorySecretStore()
      ..values['accounts'] = jsonEncode([
        {
          'kind': 'microsoft',
          'email': 'me@example.com',
          'tokens': OAuthTokens(
            accessToken: 'a',
            refreshToken: 'r',
            expiresAt: DateTime.utc(2030),
          ).toJson(),
        },
      ]);
    final accounts = Accounts(
      secrets: secrets,
      clients: {
        AccountKind.microsoft: MicrosoftCalendarProvider.oauthClient(
          clientId: 'id',
        ),
      },
      openBrowser: (_) async {},
      httpClient: MockClient((_) async => fail('no request expected')),
    );
    await accounts.load();
    await pumpApp(tester, accounts: accounts);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Disconnect'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Unitempo forgets this account's sign-in. Your calendar and its "
        'events stay as they are.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a calendar is subscribed to by its address, shown by its '
      'name, and unsubscribed', (tester) async {
    const feed =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nX-WR-CALNAME:Holidays\r\n'
        'END:VCALENDAR\r\n';
    final accounts = Accounts(
      secrets: MemorySecretStore(),
      clients: const {},
      openBrowser: (_) async {},
      httpClient: MockClient(
        (r) async => r.url.path == '/holidays.ics'
            ? http.Response(feed, 200)
            : http.Response('', 404),
      ),
    );
    await pumpApp(tester, accounts: accounts);
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Subscribe to a calendar'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Calendar address'),
      'webcal://feeds.example.org/missing.ics',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('There is no calendar at this address.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Calendar address'),
      'webcal://feeds.example.org/holidays.ics',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Holidays'), findsOneWidget);
    expect(find.text('Subscribed · feeds.example.org'), findsOneWidget);
    await tester.tap(find.text('Unsubscribe'));
    await tester.pumpAndSettle();
    expect(find.text('Unsubscribe from Holidays?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Unsubscribe'));
    await tester.pumpAndSettle();
    expect(accounts.accounts, isEmpty);
  });

  group('mail accounts', () {
    Future<(Accounts, List<(MailAccount, String)>)> addOne(
      WidgetTester tester, {
      Object? refuse,
    }) async {
      final checked = <(MailAccount, String)>[];
      final accounts = Accounts(
        secrets: MemorySecretStore(),
        clients: const {},
        openBrowser: (_) async {},
        verifyMail: (account, password) async {
          checked.add((account, password));
          if (refuse != null) throw refuse;
        },
      );
      await pumpApp(tester, accounts: accounts);
      await tester.tap(find.byTooltip('Accounts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a mail account'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Email address'),
        'me@example.org',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'secret',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Outgoing server'),
        'mail.example.org',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      return (accounts, checked);
    }

    testWidgets('one is added with its servers and a calendar', (tester) async {
      final (accounts, checked) = await addOne(tester);
      final (sending, password) = checked.single;
      expect(sending.address, 'me@example.org');
      expect(sending.username, 'me@example.org');
      expect(sending.server.port, 465);
      expect(sending.server.security, MailSecurity.tls);
      expect(password, 'secret');
      final kept = accounts.mailAccounts.single;
      expect(kept.watchInbox, isTrue);
      expect(kept.incoming.host, 'mail.example.org');
      expect(kept.incoming.port, 993);
      expect(kept.calendarId, 'work');
      expect(find.text('Add mail account'), findsNothing);
      expect(find.text('me@example.org'), findsWidgets);
      expect(find.text('Default reply address'), findsOneWidget);
    });

    testWidgets('a refused login says so and keeps nothing', (tester) async {
      final (accounts, _) = await addOne(
        tester,
        refuse: const MailException(535, 'Authentication failed'),
      );
      expect(
        find.text(
          'The mail server did not accept the password for me@example.org.',
        ),
        findsOneWidget,
      );
      expect(accounts.mailAccounts, isEmpty);
    });
  });

  group('an invitation file', () {
    const file =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nMETHOD:REQUEST\r\n'
        'BEGIN:VEVENT\r\nUID:k65@google.com\r\nSEQUENCE:0\r\n'
        'SUMMARY:Roadmap\r\nDESCRIPTION:Bring the numbers.\r\n'
        'DTSTART:20260312T150000Z\r\n'
        'DTEND:20260312T153000Z\r\n'
        'ORGANIZER:mailto:troop@gmail.example\r\n'
        'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:me@work.example\r\n'
        'END:VEVENT\r\nEND:VCALENDAR\r\n';
    final work = MailSender(
      MailAccount(
        address: 'me@work.example',
        server: const MailServer(
          host: 'mail.work.example',
          port: 465,
          security: MailSecurity.tls,
        ),
      ),
      'secret',
    );

    Future<(_Keeper, List<MailMessage>, MemoryKeptList)> open(
      WidgetTester tester, {
      MailException? refuse,
      _Keeper? keeper,
    }) async {
      keeper ??= _Keeper();
      final sent = <MailMessage>[];
      final kept = MemoryKeptList();
      await pumpApp(
        tester,
        accounts: _Senders([work]),
        store: CalendarStore(
          [keeper],
          sendMail: (message, _, _) async {
            if (refuse != null) throw refuse;
            sent.add(message);
          },
        ),
        pending: kept,
      );
      await openInvitationFile(file);
      await tester.pumpAndSettle();
      return (keeper, sent, kept);
    }

    testWidgets('opens as a pending invitation, shown on the calendar', (
      tester,
    ) async {
      final (_, _, kept) = await open(tester);
      expect(find.text('Invitation'), findsOneWidget);
      expect(find.text('Roadmap'), findsOneWidget);
      expect(find.text('Organized by troop@gmail.example'), findsOneWidget);
      expect(find.text('Bring the numbers.'), findsOneWidget);
      expect(find.text('Calendar for this event'), findsOneWidget);
      expect(kept.items, hasLength(1));
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('15:00 Roadmap'), findsOneWidget);
      await tester.tap(find.byTooltip('Pending invitations (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Roadmap'), findsOneWidget);
    });

    testWidgets('accepted, it is answered and saved to the calendar', (
      tester,
    ) async {
      final (keeper, sent, kept) = await open(tester);
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      expect(find.text('Send your answer'), findsOneWidget);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(sent.single.from, 'me@work.example');
      expect(keeper.saved, ['home k65@google.com accepted me@work.example']);
      expect(kept.items, isEmpty);
      expect(find.text('Invitation'), findsNothing);
    });

    testWidgets('an organizer the mail server will not deliver to is named, '
        'and the invitation stays', (tester) async {
      final (_, _, kept) = await open(
        tester,
        refuse: const MailException(
          550,
          'The account or domain may not exist',
          refused: 'troop@gmail.example',
        ),
      );
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The mail server will not deliver to troop@gmail.example, so the '
          'answer was not sent. Dismiss the invitation if it cannot be '
          'answered.',
        ),
        findsOneWidget,
      );
      expect(kept.items, hasLength(1));
    });

    testWidgets('a copy the calendar refuses says the answer went out, and '
        'Send tries the save again', (tester) async {
      final keeper = _Keeper()..failSave = true;
      final (_, sent, _) = await open(tester, keeper: keeper);
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The answer was sent, but the calendar refused the event (412). '
          'Send tries to save it again without mailing the answer twice.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(keeper.saved, hasLength(1));
      expect(find.text('Invitation'), findsNothing);
    });

    testWidgets('dismissed, it is dropped without an answer', (tester) async {
      final (keeper, sent, kept) = await open(tester);
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(keeper.saved, isEmpty);
      expect(kept.items, isEmpty);
      expect(find.text('Invitation'), findsNothing);
    });

    testWidgets('sent to an address not mine, it goes to the default '
        'reply address\'s calendar', (tester) async {
      final accounts = Accounts(
        secrets: MemorySecretStore(),
        clients: const {},
        openBrowser: (_) async {},
        verifyMail: (_, _) async {},
      );
      await accounts.addMailAccount(
        ServerMailAccount(
          address: 'me@work.example',
          outgoing: work.account.server,
          incoming: work.account.server,
          password: 'secret',
          calendarId: 'work',
        ),
      );
      await accounts.setDefaultReplyAddress('me@work.example');
      await pumpApp(
        tester,
        accounts: accounts,
        store: CalendarStore([_Keeper()]),
      );
      await openInvitationFile(
        file.replaceFirst('me@work.example', 'list@example.com'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Work'), findsOneWidget);
    });

    testWidgets('sent to an alias, it goes to the calendar of the account '
        'the alias belongs to', (tester) async {
      final accounts = Accounts(
        secrets: MemorySecretStore(),
        clients: const {},
        openBrowser: (_) async {},
        verifyMail: (_, _) async {},
      );
      await accounts.addMailAccount(
        ServerMailAccount(
          address: 'me@work.example',
          outgoing: work.account.server,
          incoming: work.account.server,
          password: 'secret',
          calendarId: 'work',
          aliases: const ['dma@work.example'],
        ),
      );
      await pumpApp(
        tester,
        accounts: accounts,
        store: CalendarStore([_Keeper()]),
      );
      await openInvitationFile(
        file.replaceFirst('me@work.example', 'DMA@Work.example'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Work'), findsOneWidget);
    });

    testWidgets('with no matching attendee the answer is given as the '
        'sender, a new attendee, unless another is chosen', (tester) async {
      final keeper = _Keeper();
      final sent = <MailMessage>[];
      await pumpApp(
        tester,
        accounts: _Senders([work], defaultReply: 'me@work.example'),
        store: CalendarStore([
          keeper,
        ], sendMail: (message, _, _) async => sent.add(message)),
      );
      await openInvitationFile(
        file.replaceFirst(
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:me@work.example\r\n',
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:first@example.com\r\n'
              'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:second@example.com\r\n',
        ),
      );
      await tester.pumpAndSettle();

      Future<void> accept() async {
        await tester.tap(find.text('Accept'));
        await tester.pumpAndSettle();
      }

      await accept();
      expect(find.text('Answer as'), findsOneWidget);
      expect(find.text('me@work.example (as a new attendee)'), findsOneWidget);
      expect(find.textContaining('as a new attendee.'), findsOneWidget);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(sent.single.calendar, contains('mailto:me@work.example'));
      expect(sent.single.calendar, isNot(contains('first@example.com')));
      expect(keeper.saved, ['home k65@google.com accepted me@work.example']);
    });

    testWidgets('after choosing the sender as a new attendee, changing From '
        'answers as the new sender', (tester) async {
      final other = MailSender(
        MailAccount(
          address: 'other@work.example',
          server: const MailServer(
            host: 'mail.work.example',
            port: 465,
            security: MailSecurity.tls,
          ),
        ),
        'secret',
      );
      final sent = <MailMessage>[];
      await pumpApp(
        tester,
        accounts: _Senders([work, other], defaultReply: 'me@work.example'),
        store: CalendarStore([
          _Keeper(),
        ], sendMail: (message, _, _) async => sent.add(message)),
      );
      await openInvitationFile(
        file.replaceFirst(
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:me@work.example\r\n',
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:first@example.com\r\n',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('me@work.example (as a new attendee)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('me@work.example (as a new attendee)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('me@work.example').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('other@work.example').last);
      await tester.pumpAndSettle();
      expect(
        find.text('other@work.example (as a new attendee)'),
        findsOneWidget,
      );
      expect(find.textContaining('as a new attendee.'), findsOneWidget);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(sent.single.from, 'other@work.example');
      expect(sent.single.calendar, contains('ATTENDEE'));
      expect(sent.single.calendar, contains('mailto:other@work.example'));
      expect(sent.single.calendar, isNot(contains('first@example.com')));
    });

    testWidgets('an attendee chosen in the answer dialog is answered as', (
      tester,
    ) async {
      final keeper = _Keeper();
      final sent = <MailMessage>[];
      await pumpApp(
        tester,
        accounts: _Senders([work], defaultReply: 'me@work.example'),
        store: CalendarStore([
          keeper,
        ], sendMail: (message, _, _) async => sent.add(message)),
      );
      await openInvitationFile(
        file.replaceFirst(
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:me@work.example\r\n',
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:first@example.com\r\n'
              'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:second@example.com\r\n',
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('me@work.example (as a new attendee)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('second@example.com').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('as a new attendee.'), findsNothing);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(sent.single.from, 'me@work.example');
      expect(sent.single.calendar, contains('mailto:second@example.com'));
      expect(keeper.saved, ['home k65@google.com accepted second@example.com']);
    });

    testWidgets('opened before the calendars load, it offers them once '
        'they do', (tester) async {
      final keeper = _LateKeeper();
      await pumpApp(
        tester,
        accounts: _Senders([work]),
        store: CalendarStore([keeper]),
      );
      await openInvitationFile(file);
      await tester.pumpAndSettle();
      expect(find.text('Calendar for this event'), findsNothing);
      keeper.release.complete();
      await AppScope.of(tester.element(find.text('Roadmap'))).store.reload();
      await tester.pumpAndSettle();
      expect(find.text('Calendar for this event'), findsOneWidget);
      expect(find.textContaining('Connect iCloud'), findsNothing);
    });

    testWidgets('a cancelled occurrence opens on that occurrence', (
      tester,
    ) async {
      await pumpApp(tester, store: CalendarStore([_KeptSeries()]));
      await openInvitationFile(
        file
            .replaceFirst('METHOD:REQUEST', 'METHOD:CANCEL')
            .replaceFirst(
              'SEQUENCE:0',
              'SEQUENCE:1\r\nRECURRENCE-ID:20260319T150000Z',
            ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thursday, March 19 · 15:00 UTC'), findsOneWidget);
      expect(find.text('The organizer cancelled this event.'), findsOneWidget);
    });

    testWidgets('a file that is no invitation says so', (tester) async {
      await pumpApp(tester);
      await openInvitationFile('hello');
      await tester.pumpAndSettle();
      expect(
        find.text('This file is not an invitation Unitempo can open.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('a cancelled copy says so and can be removed', (tester) async {
    final cancelled = CalendarEvent(
      providerId: 'home/k65.ics',
      accountId: 'me@example.com',
      calendarId: 'home',
      title: 'Roadmap',
      startUtc: DateTime.utc(2026, 3, 11, 15),
      endUtc: DateTime.utc(2026, 3, 11, 16),
      organizerEmail: 'troop@gmail.example',
      userIsOrganizer: false,
      userIsInvited: true,
      userResponse: Response.accepted,
      answerByMail: true,
      canRespond: false,
      cancelled: true,
    );
    final provider = _OneEvent(cancelled);
    await pumpApp(tester, store: CalendarStore([provider]));
    await tester.tap(find.text('Roadmap'));
    await tester.pumpAndSettle();
    expect(find.text('The organizer cancelled this event.'), findsOneWidget);
    expect(find.text('CDT Wed 10:00'), findsOneWidget);
    expect(find.textContaining('Apple Calendar'), findsNothing);
    await tester.tap(find.text('Remove from calendar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(provider.cancelled, ['home/k65.ics']);
  });

  group('a copy of someone else\'s meeting', () {
    CalendarEvent copy({String? seriesId, bool answerByMail = true}) =>
        CalendarEvent(
          providerId: seriesId == null
              ? 'home/k65.ics'
              : '$seriesId@20260311T150000Z',
          seriesId: seriesId,
          accountId: 'me@example.com',
          calendarId: 'home',
          title: 'Roadmap',
          startUtc: DateTime.utc(2026, 3, 11, 15),
          endUtc: DateTime.utc(2026, 3, 11, 16),
          organizerEmail: 'troop@gmail.example',
          userIsOrganizer: false,
          userIsInvited: true,
          userResponse: Response.accepted,
          answerByMail: answerByMail,
        );

    Future<void> remove(WidgetTester tester) async {
      await tester.tap(find.text('Roadmap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from calendar'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
    }

    testWidgets('is removed from the calendar without an answer', (
      tester,
    ) async {
      final provider = _OneEvent(copy());
      final sent = <MailMessage>[];
      await pumpApp(
        tester,
        store: CalendarStore([
          provider,
        ], sendMail: (message, _, _) async => sent.add(message)),
      );
      await remove(tester);
      expect(provider.cancelled, ['home/k65.ics']);
      expect(sent, isEmpty);
    });

    testWidgets('in a series is removed as the whole series', (tester) async {
      final provider = _OneEvent(copy(seriesId: 'home/s.ics'));
      await pumpApp(tester, store: CalendarStore([provider]));
      await remove(tester);
      expect(provider.cancelled, ['home/s.ics']);
    });

    testWidgets('that its provider answers for offers no removal', (
      tester,
    ) async {
      await pumpApp(
        tester,
        store: CalendarStore([_OneEvent(copy(answerByMail: false))]),
      );
      await tester.tap(find.text('Roadmap'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from calendar'), findsNothing);
    });
  });

  testWidgets('all-day events take at most two rows, the rest behind '
      '"+N more"', (tester) async {
    final day = DateTime.utc(2026, 3, 11);
    final holidays = [
      for (final name in ['Alpha', 'Bravo', 'Charlie', 'Delta'])
        CalendarEvent(
          providerId: 'home/$name',
          accountId: 'me@example.com',
          calendarId: 'home',
          title: name,
          startUtc: day,
          endUtc: day.add(const Duration(days: 1)),
          allDay: true,
          userIsOrganizer: true,
        ),
    ];
    await pumpApp(tester, store: CalendarStore([_Events(holidays)]));
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Bravo'), findsNothing);
    expect(find.text('+3 more'), findsOneWidget);
    await tester.tap(find.text('+3 more'));
    await tester.pumpAndSettle();
    for (final name in ['Alpha', 'Bravo', 'Charlie', 'Delta']) {
      expect(find.text(name), findsWidgets);
    }
    await tester.tap(find.text('Delta'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Delta'), findsOneWidget);
  });

  group('the daylight setting', () {
    const houston = (latitude: 29.7604, longitude: -95.3698);

    Future<Settings> openSettings(
      WidgetTester tester, {
      Settings? settings,
      ReadLocation? read,
    }) async {
      final scope = await pumpApp(tester, settings: settings, read: read);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      return scope.settings;
    }

    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('is off, and turning it on reads the device', (tester) async {
      final settings = await openSettings(
        tester,
        read: ({required ask}) async => houston,
      );
      final daylight = find.widgetWithText(SwitchListTile, 'Daylight');
      expect(tester.widget<SwitchListTile>(daylight).value, isFalse);
      await tapVisible(tester, daylight);
      expect(settings.place, const Place(29.76, -95.37));
      expect(find.text('29.76, -95.37, from this device'), findsOneWidget);
    });

    testWidgets('typed coordinates pin the place until the device is chosen '
        'again', (tester) async {
      final settings = await openSettings(
        tester,
        settings: Settings()..daylight = true,
        read: ({required ask}) async => houston,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Latitude'),
        '52.52',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Longitude'),
        '13.40',
      );
      await tapVisible(tester, find.text('Use These'));
      expect(settings.place, const Place(52.52, 13.4, pinned: true));
      expect(find.text('52.52, 13.40, entered'), findsOneWidget);

      await tapVisible(tester, find.text("Use This Device's Location"));
      expect(settings.place, const Place(29.76, -95.37));
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, 'Latitude'))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Use These'),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('turning it on says the device is being asked until it '
        'answers', (tester) async {
      final device = Completer<({double latitude, double longitude})?>();
      await openSettings(tester, read: ({required ask}) => device.future);
      await tapVisible(tester, find.widgetWithText(SwitchListTile, 'Daylight'));
      expect(find.text('Asking this device for its location…'), findsOneWidget);
      device.complete(houston);
      await tester.pumpAndSettle();
      expect(find.text('Asking this device for its location…'), findsNothing);
      expect(find.text('29.76, -95.37, from this device'), findsOneWidget);
    });

    testWidgets('a latitude past 90 cannot be used', (tester) async {
      await openSettings(tester, settings: Settings()..daylight = true);
      await tester.enterText(find.widgetWithText(TextField, 'Latitude'), '91');
      await tester.enterText(
        find.widgetWithText(TextField, 'Longitude'),
        '13.40',
      );
      await tester.pump();
      final use = find.widgetWithText(FilledButton, 'Use These');
      expect(tester.widget<FilledButton>(use).onPressed, isNull);
    });

    testWidgets('a device with no location says so', (tester) async {
      final scope = await pumpApp(
        tester,
        settings: Settings()..daylight = true,
      );
      await scope.locator.refresh();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This device gave no location. Enter coordinates to show daylight.',
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('settings name the device\'s zone by abbreviation and offset', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'This device\'s time zone: CDT, UTC−5. Unitempo uses it only to '
        'show local times.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a series notes daylight saving by the zone\'s abbreviations', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('New event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Does not repeat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(RegExp(r'CST instead of \d\d:\d\d CDT\.')),
      findsWidgets,
    );
  });

  testWidgets('a cancelled meeting from Exchange asks for no answer', (
    tester,
  ) async {
    final cancelled = CalendarEvent(
      providerId: 'cal/m1',
      accountId: 'me@contoso.example',
      calendarId: 'cal',
      title: 'Canceled: Roadmap',
      startUtc: DateTime.utc(2026, 3, 11, 15),
      endUtc: DateTime.utc(2026, 3, 11, 16),
      organizerEmail: 'troop@gmail.example',
      userIsOrganizer: false,
      userIsInvited: true,
      canRespond: false,
      cancelled: true,
    );
    await pumpApp(tester, store: CalendarStore([_OneEvent(cancelled)]));
    await tester.tap(find.text('Canceled: Roadmap'));
    await tester.pumpAndSettle();
    expect(find.text('The organizer cancelled this event.'), findsOneWidget);
    expect(find.textContaining('Apple Calendar'), findsNothing);
    expect(find.text('Awaiting your answer'), findsNothing);
  });

  testWidgets('removing an occurrence of a cancelled series removes the '
      'series', (tester) async {
    final occurrence = CalendarEvent(
      providerId: 'home/s.ics@20260311T150000Z',
      seriesId: 'home/s.ics',
      accountId: 'me@example.com',
      calendarId: 'home',
      title: 'Weekly',
      startUtc: DateTime.utc(2026, 3, 11, 15),
      endUtc: DateTime.utc(2026, 3, 11, 16),
      organizerEmail: 'troop@gmail.example',
      userIsOrganizer: false,
      userIsInvited: true,
      userResponse: Response.accepted,
      answerByMail: true,
      canRespond: false,
      cancelled: true,
    );
    final provider = _OneEvent(occurrence);
    await pumpApp(tester, store: CalendarStore([provider]));
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from calendar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(provider.cancelled, ['home/s.ics']);
  });

  testWidgets('an iCloud invitation is answered in Apple\'s apps', (
    tester,
  ) async {
    final invitation = CalendarEvent(
      providerId: 'home/k65.ics',
      accountId: 'me@icloud.example',
      calendarId: 'home',
      title: 'Roadmap',
      startUtc: DateTime.utc(2026, 3, 11, 15),
      endUtc: DateTime.utc(2026, 3, 11, 16),
      organizerEmail: 'troop@gmail.example',
      userIsOrganizer: false,
      userIsInvited: true,
      canRespond: false,
      attendees: const [
        Attendee(
          email: 'me@icloud.example',
          status: AttendeeStatus.needsAction,
        ),
      ],
    );
    await pumpApp(tester, store: CalendarStore([_OneEvent(invitation)]));
    await tester.tap(find.text('Roadmap'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Answer this invitation in Apple Calendar or Mail. iCloud does not '
        'send answers from other apps to the organizer.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Accept'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Your answer'), findsNothing);
  });

  group('an invitation added by Apple\'s apps', () {
    final invitation = CalendarEvent(
      providerId: 'home/k65.ics',
      accountId: 'me@example.com',
      calendarId: 'home',
      title: 'Roadmap',
      startUtc: DateTime.utc(2026, 3, 11, 15),
      endUtc: DateTime.utc(2026, 3, 11, 16),
      organizerEmail: 'troop@gmail.example',
      userIsOrganizer: false,
      userIsInvited: true,
      answerByMail: true,
      attendees: const [
        Attendee(email: 'me@example.com', status: AttendeeStatus.needsAction),
      ],
    );
    final icloudMail = MailSender(
      MailAccount(address: 'me@icloud.example', server: iCloudMailServer),
      'app-password',
    );

    Future<(_MailEvent, List<(MailMessage, MailAccount, String)>)> open(
      WidgetTester tester, {
      required String invited,
      required List<MailSender> senders,
      String? defaultReply,
    }) async {
      final provider = _MailEvent(invitation, invited);
      final sent = <(MailMessage, MailAccount, String)>[];
      await pumpApp(
        tester,
        accounts: _Senders(senders, defaultReply: defaultReply),
        store: CalendarStore(
          [provider],
          sendMail: (message, account, password) async =>
              sent.add((message, account, password)),
        ),
      );
      await tester.tap(find.text('Roadmap'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      return (provider, sent);
    }

    testWidgets('is answered by mail from the invited address', (tester) async {
      final (provider, sent) = await open(
        tester,
        invited: 'me@icloud.example',
        senders: [icloudMail],
      );
      expect(find.text('Send your answer'), findsOneWidget);
      expect(find.text('To: troop@gmail.example'), findsOneWidget);
      expect(find.text('me@icloud.example'), findsOneWidget);
      expect(
        find.text(
          'me@icloud.example has accepted: Roadmap\n'
          'Wednesday, March 11 · 15:00 UTC',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('was not invited'), findsNothing);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      final (message, account, password) = sent.single;
      expect(message.to, 'troop@gmail.example');
      expect(message.from, 'me@icloud.example');
      expect(message.calendarMethod, 'REPLY');
      expect(account.server.host, 'smtp.mail.me.com');
      expect(password, 'app-password');
      expect(provider.saved, [Response.accepted]);
      expect(find.text('Send your answer'), findsNothing);
    });

    testWidgets('from another address, says what each organizer sees', (
      tester,
    ) async {
      await open(tester, invited: 'me@work.example', senders: [icloudMail]);
      expect(
        find.text(
          'me@work.example has accepted: Roadmap\n'
          'Wednesday, March 11 · 15:00 UTC',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'me@icloud.example was not invited. Google calendars record the '
          'answer for me@work.example; Microsoft calendars add '
          'me@icloud.example as a new attendee and leave me@work.example '
          'unanswered.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('from the invited address first, else the default', (
      tester,
    ) async {
      final work = MailSender(
        MailAccount(
          address: 'me@work.example',
          server: const MailServer(
            host: 'mail.work.example',
            port: 465,
            security: MailSecurity.tls,
          ),
        ),
        'secret',
      );
      final (_, sent) = await open(
        tester,
        invited: 'me@work.example',
        senders: [icloudMail, work],
        defaultReply: 'me@icloud.example',
      );
      expect(find.textContaining('was not invited'), findsNothing);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(sent.single.$1.from, 'me@work.example');
      expect(sent.single.$2.server.host, 'mail.work.example');
    });

    testWidgets('from the default when the invited address is not mine', (
      tester,
    ) async {
      final work = MailSender(
        MailAccount(
          address: 'me@work.example',
          server: const MailServer(
            host: 'mail.work.example',
            port: 465,
            security: MailSecurity.tls,
          ),
        ),
        'secret',
      );
      final (_, sent) = await open(
        tester,
        invited: 'list@example.com',
        senders: [icloudMail, work],
        defaultReply: 'me@work.example',
      );
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(sent.single.$1.from, 'me@work.example');
    });

    testWidgets('with no address to send from, nothing can be sent', (
      tester,
    ) async {
      final (provider, sent) = await open(
        tester,
        invited: 'me@example.com',
        senders: const [],
      );
      expect(
        find.text(
          'None of your accounts has an address Unitempo can send the answer '
          'from. Add a mail account under Accounts, or connect iCloud to '
          'answer from your iCloud Mail address.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Send'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      expect(provider.saved, isEmpty);
    });
  });

  testWidgets('an iCloud meeting warns that some answers go by mail', (
    tester,
  ) async {
    final meeting = CalendarEvent(
      providerId: 'home/sync.ics',
      accountId: 'me@icloud.example',
      calendarId: 'home',
      title: 'Sync',
      startUtc: DateTime.utc(2026, 3, 11, 15),
      endUtc: DateTime.utc(2026, 3, 11, 16),
      userIsOrganizer: true,
      answersByMailMayBeMissing: true,
      attendees: const [
        Attendee(
          email: 'test@contoso.example',
          status: AttendeeStatus.needsAction,
        ),
      ],
    );
    await pumpApp(tester, store: CalendarStore([_OneEvent(meeting)]));
    await tester.tap(find.text('Sync'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Some calendars, Microsoft 365 and Outlook.com among them, send their '
        "answers by email to the organizer's address. Those answers show here "
        'when Unitempo looks for invitations in that inbox.',
      ),
      findsOneWidget,
    );
  });
}

/// Accounts whose mail senders are given.
class _Senders extends Accounts {
  _Senders(this.senders, {this.defaultReply})
    : super(
        secrets: MemorySecretStore(),
        clients: const {},
        openBrowser: (_) async {},
      );

  final List<MailSender> senders;
  final String? defaultReply;

  @override
  String? get defaultReplyAddress => defaultReply;

  @override
  Future<List<MailSender>> mailSenders() async => senders;
}

/// One invitation answered by mail, recording the answers saved.
class _MailEvent extends _OneEvent implements AnswersByMail {
  _MailEvent(super.event, this.invitedAddress);

  final String invitedAddress;
  final saved = <Response>[];

  @override
  Future<MailInvitation> mailInvitation(String id) async => MailInvitation(
    uid: 'k65@google.com',
    sequence: 0,
    organizer: event.organizerEmail!,
    title: event.title,
    startUtc: event.startUtc,
    invitedAddress: invitedAddress,
  );

  @override
  Future<void> saveAnswer(String id, Response response) async =>
      saved.add(response);
}

/// An account that keeps the copies of invitations, recording each.
class _Keeper implements CalendarProvider, KeepsInvitationCopies {
  final saved = <String>[];

  /// Refuses the next copy, once.
  var failSave = false;

  @override
  String get accountId => 'me@icloud.example';

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(id: 'home', accountId: accountId, name: 'Home', writable: true),
    Calendar(id: 'work', accountId: accountId, name: 'Work', writable: true),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async =>
      const [];

  @override
  Future<CopyRef?> findCopy(ReceivedInvitation invitation) async => null;

  @override
  Future<void> saveCopy(
    String calendarId,
    ReceivedInvitation invitation,
    Response response,
    String attendee,
  ) async {
    if (failSave) {
      failSave = false;
      throw const ProviderException(412, 'Precondition Failed');
    }
    saved.add('$calendarId ${invitation.uid} ${response.name} $attendee');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A [_Keeper] holding a weekly copy, which a cancellation reaches.
class _KeptSeries extends _Keeper {
  @override
  Future<CopyRef?> findCopy(ReceivedInvitation invitation) async =>
      (id: 'home/series.ics', sequence: 0);

  @override
  Future<void> cancelCopy(String id, ReceivedInvitation cancellation) async {}

  @override
  Future<CalendarEvent> copyEvent(String id, {DateTime? occurrence}) async {
    final start = occurrence ?? DateTime.utc(2026, 3, 12, 15);
    return CalendarEvent(
      providerId: occurrence == null ? id : '$id@occurrence',
      seriesId: occurrence == null ? null : id,
      accountId: accountId,
      calendarId: 'home',
      title: 'Roadmap',
      startUtc: start,
      endUtc: start.add(const Duration(minutes: 30)),
      organizerEmail: 'troop@gmail.example',
      userIsOrganizer: false,
      userIsInvited: true,
      userResponse: Response.accepted,
      answerByMail: true,
      cancelled: occurrence != null,
    );
  }
}

/// A [_Keeper] whose calendars are missing until the test releases them.
class _LateKeeper extends _Keeper {
  final release = Completer<void>();

  @override
  Future<List<Calendar>> listCalendars() async =>
      release.isCompleted ? super.listCalendars() : const [];
}

/// A provider with [events], on one calendar.
/// A provider with two calendars, Family listed first.
class _TwoCalendars implements CalendarProvider {
  _TwoCalendars(this.events);

  final List<CalendarEvent> events;

  @override
  String get accountId => 'me@example.com';

  @override
  Future<List<Calendar>> listCalendars() async => [
    for (final (id, name) in [('family', 'Family'), ('work', 'Work')])
      Calendar(id: id, accountId: accountId, name: name, writable: true),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async =>
      events;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CalendarEvent _event(String title, String calendarId, DateTime start) =>
    CalendarEvent(
      providerId: title,
      accountId: 'me@example.com',
      calendarId: calendarId,
      title: title,
      startUtc: start,
      endUtc: start.add(const Duration(hours: 1)),
      userIsOrganizer: true,
    );

class _Events implements CalendarProvider {
  _Events(this.events, {this.canInvite = true, this.canInviteToSeries = true});

  final List<CalendarEvent> events;
  final bool canInvite, canInviteToSeries;

  @override
  String get accountId => 'me@example.com';

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(
      id: 'home',
      accountId: accountId,
      name: 'Home',
      writable: true,
      canInvite: canInvite,
      canInviteToSeries: canInviteToSeries,
    ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async =>
      events;

  @override
  Future<CalendarEvent> getEvent(String id) async =>
      events.firstWhere((e) => e.providerId == id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An account that never answers.
class _Silent implements CalendarProvider {
  @override
  String get accountId => 'silent@example.com';

  @override
  Future<List<Calendar>> listCalendars() => Completer<List<Calendar>>().future;

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) =>
      Completer<List<CalendarEvent>>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A provider that keeps the ranges it is asked for and answers each when
/// [gate] opens.
class _Asked extends _Events {
  _Asked() : super(const []);

  final asked = <(DateTime, DateTime)>[];
  var gate = Completer<void>()..complete();

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async {
    asked.add((from, to));
    await gate.future;
    return const [];
  }
}

/// A provider that answers only with the events in the range asked for.
class _Ranged extends _Events {
  _Ranged(super.events);

  @override
  Future<List<CalendarEvent>> listEvents(DateTime from, DateTime to) async => [
    for (final e in events)
      if (e.startUtc.isBefore(to) && e.endUtc.isAfter(from)) e,
  ];
}

/// A provider with one event, on one calendar.
class _OneEvent implements CalendarProvider {
  _OneEvent(this.event);

  final CalendarEvent event;

  @override
  String get accountId => event.accountId;

  @override
  Future<List<Calendar>> listCalendars() async => [
    Calendar(
      id: event.calendarId,
      accountId: event.accountId,
      name: 'Home',
      writable: true,
    ),
  ];

  @override
  Future<List<CalendarEvent>> listEvents(
    DateTime fromUtc,
    DateTime toUtc,
  ) async => [event];

  final cancelled = <String>[];

  @override
  Future<CalendarEvent> getEvent(String id) async => event;

  @override
  Future<void> cancelEvent(String id) async => cancelled.add(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FilledButton _sendButton(WidgetTester tester) =>
    tester.widget(find.widgetWithText(FilledButton, 'Preview and send'));

/// The sample calendar, saving only once the test opens [gate].
class _SlowSaves extends SampleProvider {
  _SlowSaves() : super(now: testNow);

  final gate = Completer<void>();

  @override
  Future<CalendarEvent> createEvent(NewEvent event) async {
    await gate.future;
    return super.createEvent(event);
  }
}
