// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:file_selector_ios/file_selector_ios.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unitempo/state/calendar_store.dart';
import 'package:unitempo/ui/open_invitation.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the invitation picker opens on iPhone and iPad', () async {
    const channel =
        'dev.flutter.pigeon.file_selector_ios.FileSelectorApi.openFile';
    var asked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(channel, (_) async {
          asked = true;
          return const StandardMessageCodec().encodeMessage([<String>[]]);
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler(channel, null),
    );
    FileSelectorPlatform.instance = FileSelectorIOS();

    await pickInvitationFile();

    expect(asked, isTrue);
  });

  group('an event file', () {
    String vevent(String uid, String title, String day) =>
        'BEGIN:VEVENT\r\nUID:$uid\r\nSUMMARY:$title\r\n'
        'DTSTART:${day}T150000Z\r\nDTEND:${day}T160000Z\r\n'
        'ORGANIZER:mailto:desk@example.com\r\nEND:VEVENT\r\n';
    final file =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nMETHOD:PUBLISH\r\n'
        '${vevent('a@example.com', 'Shift A', '20261204')}'
        '${vevent('b@example.com', 'Shift B', '20261205')}'
        'END:VCALENDAR\r\n';

    testWidgets('opening a PUBLISH file shows its events and adds them to '
        'the chosen calendar', (tester) async {
      final keeper = _EventKeeper();
      await pumpApp(tester, store: CalendarStore([keeper]));
      await openInvitationFile(file);
      await tester.pumpAndSettle();
      expect(find.text('Events'), findsOneWidget);
      expect(find.text('Shift A'), findsOneWidget);
      expect(find.text('Shift B'), findsOneWidget);
      expect(find.text('Add to'), findsOneWidget);
      await tester.tap(find.text('Add to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Work').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 2 events'));
      await tester.pumpAndSettle();
      expect(keeper.added, ['work a@example.com', 'work b@example.com']);
      expect(find.text('2 events added'), findsOneWidget);
      expect(find.text('Shift A'), findsNothing);
    });

    testWidgets('an event the calendar already holds is not counted', (
      tester,
    ) async {
      final keeper = _EventKeeper()..held.add('a@example.com');
      await pumpApp(tester, store: CalendarStore([keeper]));
      await openInvitationFile(file);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 2 events'));
      await tester.pumpAndSettle();
      expect(keeper.added, ['home b@example.com']);
      expect(find.text('1 event added'), findsOneWidget);
    });

    testWidgets('an event the calendar refuses does not stop the others', (
      tester,
    ) async {
      final keeper = _EventKeeper()..refused.add('a@example.com');
      await pumpApp(tester, store: CalendarStore([keeper]));
      await openInvitationFile(file);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 2 events'));
      await tester.pumpAndSettle();
      expect(keeper.added, ['home b@example.com']);
      expect(find.text('1 event added'), findsOneWidget);
    });

    testWidgets('when every event fails the page shows the first failure', (
      tester,
    ) async {
      final keeper = _EventKeeper()
        ..refused.addAll(['a@example.com', 'b@example.com']);
      await pumpApp(tester, store: CalendarStore([keeper]));
      await openInvitationFile(file);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 2 events'));
      await tester.pumpAndSettle();
      expect(keeper.added, isEmpty);
      expect(find.textContaining('403'), findsOneWidget);
      expect(find.text('Shift A'), findsOneWidget);
    });

    testWidgets('with no calendar that keeps copies the page says so', (
      tester,
    ) async {
      await pumpApp(tester);
      await openInvitationFile(file);
      await tester.pumpAndSettle();
      expect(find.text('Shift A'), findsOneWidget);
      expect(
        find.text(
          'None of your calendars can take these events. Connect an iCloud '
          'or CalDAV calendar to add them.',
        ),
        findsOneWidget,
      );
      expect(find.text('Add 2 events'), findsNothing);
    });
  });
}

/// An account that keeps added events, recording each.
class _EventKeeper implements CalendarProvider, KeepsInvitationCopies {
  final added = <String>[];

  /// UIDs the calendars already hold.
  final held = <String>{};

  /// UIDs the calendars answer with a 403.
  final refused = <String>{};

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
  Future<void> addEvent(String calendarId, ReceivedInvitation event) async {
    if (held.contains(event.uid)) {
      throw const ProviderException(412, 'Precondition Failed');
    }
    if (refused.contains(event.uid)) {
      throw const ProviderException(403, 'Forbidden');
    }
    added.add('$calendarId ${event.uid}');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
