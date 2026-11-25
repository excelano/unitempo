// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'caldav.dart';

/// iCloud Calendar, signed in with an Apple ID and an app-specific
/// password. iCloud schedules, and expands series on the server reliably.
class ICloudCalendarProvider extends CalDavCalendarProvider {
  ICloudCalendarProvider({
    required super.accountId,
    required super.password,
    super.httpClient,
    Uri? server,
    super.newUid,
    super.now,
    super.otherAddresses,
  }) : super(
         server: server ?? Uri.parse('https://caldav.icloud.com/'),
         expandOnServer: true,
       );
}
