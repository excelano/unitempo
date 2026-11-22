// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'app.dart';
import 'sample/sample_provider.dart';
import 'state/calendar_store.dart';
import 'state/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final zone = await _deviceZone();
  runApp(
    AppScope(
      settings: Settings(),
      store: CalendarStore([SampleProvider(now: DateTime.now().toUtc())]),
      deviceZone: zone,
      clock: DateTime.now,
      child: const UnitempoApp(),
    ),
  );
}

/// The device's IANA zone, or UTC when the platform names none the zone
/// database knows.
Future<String> _deviceZone() async {
  try {
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    localTime(DateTime.now(), zone);
    return zone;
  } on Object {
    return 'UTC';
  }
}
