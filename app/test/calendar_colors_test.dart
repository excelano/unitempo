// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo/state/settings.dart';
import 'package:unitempo/ui/views/event_block.dart';
import 'package:unitempo/ui/calendar_colors.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

void main() {
  const plain = Calendar(
    id: 'family',
    accountId: 'me@example.com',
    name: 'Family',
    writable: true,
  );
  const coloured = Calendar(
    id: 'work',
    accountId: 'me@example.com',
    name: 'Work',
    writable: true,
    color: 0xFF0B8043,
  );

  test('the override wins, then the calendar\'s own, then a swatch', () {
    expect(baseColor(coloured, override: 0xFF4A8BD6), 0xFF4A8BD6);
    expect(baseColor(coloured), 0xFF0B8043);
    expect(calendarSwatches, contains(baseColor(plain)));
  });

  test('a calendar without a colour keeps its swatch whatever else is '
      'connected', () {
    expect(baseColor(plain), fallbackColor('me@example.com', 'family'));
    expect(
      fallbackColor('me@example.com', 'family'),
      fallbackColor('me@example.com', 'family'),
    );
    final spread = {
      for (var i = 0; i < 40; i++) fallbackColor('a@example.com', 'cal$i'),
    };
    expect(spread.length, greaterThan(6));
  });

  test('text on a block is dark on a light fill and light on a dark one', () {
    for (final brightness in Brightness.values) {
      for (final swatch in [...calendarSwatches, 0xFFFFFF00, 0xFF000080]) {
        final (fill, ink) = blockColors(swatch, brightness);
        final contrast =
            (fill.computeLuminance() + 0.05) / (ink.computeLuminance() + 0.05);
        expect(
          contrast > 1 ? contrast : 1 / contrast,
          greaterThanOrEqualTo(4.5),
          reason: '${swatch.toRadixString(16)} $brightness',
        );
      }
    }
  });

  test('an override is kept on the device and can be undone', () async {
    final kept = MemorySettingsStore();
    final settings = Settings(kept: kept)
      ..colorCalendar('me@example.com', 'family', 0xFF4A8BD6);
    await settings.saved;
    final again = Settings(kept: kept);
    await again.load();
    expect(again.calendarColor('me@example.com', 'family'), 0xFF4A8BD6);
    expect(again.calendarColor('me@example.com', 'work'), isNull);
    again.colorCalendar('me@example.com', 'family', null);
    await again.saved;
    expect(kept.values['calendarColors'], isEmpty);
  });

  testWidgets('a calendar is given a swatch from the calendars dialog, and '
      'given back its own colour', (tester) async {
    final scope = await pumpApp(tester);
    final account = scope.store.calendars.first.accountId;

    /// The fills of the work calendar's blocks in the grid.
    Set<Color> workFills() => {
      for (final element in find.byType(EventBlock).evaluate())
        if ((element.widget as EventBlock).event case final e
            when e.calendarId == 'work' && !e.awaitingAnswer)
          tester
              .widget<Material>(
                find
                    .descendant(
                      of: find.byWidget(element.widget),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .color!,
    };
    Color fill(int base) => blockColors(base, Brightness.light).$1;
    expect(workFills(), {fill(fallbackColor(account, 'work'))});

    await tester.tap(find.byTooltip('Calendars'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Color of Work'));
    await tester.pumpAndSettle();
    final checked = find.byWidgetPredicate(
      (w) =>
          w is Icon && w.icon == Icons.check && w.color != Colors.transparent,
    );
    expect(checked, findsOneWidget);
    await tester.tap(find.byTooltip('Navy'));
    await tester.pumpAndSettle();
    expect(scope.settings.calendarColor(account, 'work'), 0xFF1C4C86);
    expect(find.byTooltip('Navy'), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(workFills(), {fill(0xFF1C4C86)});

    await tester.tap(find.byTooltip('Calendars'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Color of Work'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use the automatic color'));
    await tester.pumpAndSettle();
    expect(scope.settings.calendarColor(account, 'work'), isNull);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(workFills(), {fill(fallbackColor(account, 'work'))});
  });
}
