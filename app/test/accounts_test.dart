// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:unitempo/accounts/accounts.dart';
import 'package:unitempo/accounts/secret_store.dart';
import 'package:unitempo/l10n/app_localizations.dart';
import 'package:unitempo/ui/accounts_page.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'harness.dart';

const _multistatus = '<?xml version="1.0"?><multistatus xmlns="DAV:">';

void main() {
  group('sign-in page', donePageTests);
  group('on Play services', playServicesTests);
  group('through a sign-in sheet', signInSheetTests);
  final clients = {
    AccountKind.google: GoogleCalendarProvider.oauthClient(
      clientId: 'id',
      clientSecret: 's',
    ),
    AccountKind.microsoft: MicrosoftCalendarProvider.oauthClient(
      clientId: 'id',
    ),
  };
  final tokens = OAuthTokens(
    accessToken: 'a',
    refreshToken: 'r',
    expiresAt: DateTime.utc(2030),
  );

  Future<Accounts> loaded(
    SecretStore secrets, {
    Map<AccountKind, OAuthClient> clients = const {},
    http.Client? httpClient,
  }) async {
    final accounts = Accounts(
      secrets: secrets,
      clients: clients,
      openBrowser: (_) async {},
      httpClient:
          httpClient ?? MockClient((_) async => http.Response('{}', 200)),
    );
    await accounts.load();
    return accounts;
  }

  MemorySecretStore stored() => MemorySecretStore()
    ..values['accounts'] = jsonEncode([
      {'kind': 'google', 'email': 'me@example.com', 'tokens': tokens.toJson()},
      {
        'kind': 'microsoft',
        'email': 'me@contoso.com',
        'tokens': tokens.toJson(),
      },
    ]);

  test('stored accounts come back as providers of their kind', () async {
    final accounts = await loaded(stored(), clients: clients);
    expect(
      [for (final a in accounts.accounts) a.email],
      ['me@example.com', 'me@contoso.com'],
    );
    expect(accounts.providers, [
      isA<GoogleCalendarProvider>(),
      isA<MicrosoftCalendarProvider>(),
    ]);
  });

  test('everything is kept under the one key', () async {
    final secrets = stored();
    await loaded(secrets, clients: clients);
    expect(secrets.values.keys, ['accounts']);
  });

  test('an account whose kind this build cannot connect is skipped', () async {
    final accounts = await loaded(
      stored(),
      clients: {AccountKind.microsoft: clients[AccountKind.microsoft]!},
    );
    expect(
      [for (final a in accounts.accounts) a.kind],
      [AccountKind.microsoft],
    );
  });

  test('disconnecting forgets the account and its tokens', () async {
    final secrets = stored();
    final accounts = await loaded(secrets, clients: clients);
    await accounts.disconnect(accounts.accounts.first);
    expect(
      (jsonDecode(secrets.values['accounts']!) as Map)['calendars'],
      hasLength(1),
    );
    expect(
      [
        for (final a in (await loaded(secrets, clients: clients)).accounts)
          a.email,
      ],
      ['me@contoso.com'],
    );
  });

  group('iCloud', () {
    final icloudServer = MockClient((r) async {
      if (r.headers['authorization'] !=
          'Basic ${base64.encode(utf8.encode('me@icloud.example:abcd-efgh-ijkl-mnop'))}') {
        return http.Response('', 401);
      }
      return switch (r.url.path) {
        '/' => http.Response(
          '$_multistatus<response><href>/</href><propstat><prop>'
          '<current-user-principal><href>/1/principal/</href>'
          '</current-user-principal></prop></propstat></response></multistatus>',
          207,
        ),
        '/1/principal/' => http.Response(
          '$_multistatus<response><href>/1/principal/</href><propstat><prop>'
          '<calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav">'
          '<href xmlns="DAV:">/1/calendars/</href></calendar-home-set>'
          '<calendar-user-address-set xmlns="urn:ietf:params:xml:ns:caldav">'
          '<href xmlns="DAV:">mailto:me@example.com</href>'
          '<href xmlns="DAV:">mailto:someone@icloud.com</href>'
          '</calendar-user-address-set>'
          '</prop></propstat></response></multistatus>',
          207,
        ),
        '/1/calendars/home/shared.ics' => http.Response(
          [
            'BEGIN:VCALENDAR',
            'VERSION:2.0',
            'BEGIN:VEVENT',
            'UID:shared@exchange.example',
            'SUMMARY:Interview',
            'DTSTART:20261204T150000Z',
            'DTEND:20261204T160000Z',
            'ORGANIZER;SCHEDULE-AGENT=NONE:mailto:jonas@uni.example',
            'ATTENDEE;PARTSTAT=ACCEPTED;SCHEDULE-AGENT=NONE:'
                'mailto:marten@uni.example',
            'ATTENDEE;PARTSTAT=NEEDS-ACTION;SCHEDULE-AGENT=NONE:'
                'mailto:me@example.org',
            'END:VEVENT',
            'END:VCALENDAR',
          ].join('\r\n'),
          200,
        ),
        _ => http.Response('$_multistatus</multistatus>', 207),
      };
    });

    Accounts icloudAccounts(SecretStore secrets) => Accounts(
      secrets: secrets,
      clients: const {},
      openBrowser: (_) async {},
      httpClient: icloudServer,
    );

    test('a stored iCloud account loads without an OAuth client', () async {
      final secrets = MemorySecretStore()
        ..values['accounts'] = jsonEncode([
          {'kind': 'icloud', 'email': 'me@icloud.example', 'password': 'pw'},
        ]);
      final accounts = Accounts(
        secrets: secrets,
        clients: const {},
        openBrowser: (_) async {},
      );
      await accounts.load();
      expect(accounts.providers.single, isA<ICloudCalendarProvider>());
      expect(accounts.accounts.single.kind, AccountKind.icloud);
    });

    test('a copy Apple\'s apps made answers as the user\'s mail account '
        'among its attendees', () async {
      final secrets = MemorySecretStore()
        ..values['accounts'] = jsonEncode({
          'calendars': [
            {
              'kind': 'icloud',
              'email': 'me@icloud.example',
              'password': 'abcd-efgh-ijkl-mnop',
            },
          ],
          'mail': [
            {
              'address': 'me@example.org',
              'outgoing': {
                'host': 'mail.example.org',
                'port': 465,
                'security': 'tls',
              },
              'incoming': {
                'host': 'mail.example.org',
                'port': 993,
                'security': 'tls',
              },
              'username': 'me@example.org',
              'password': 'secret',
            },
          ],
        });
      final accounts = icloudAccounts(secrets);
      await accounts.load();
      final mail = await (accounts.providers.single as AnswersByMail)
          .mailInvitation(
            '${Uri.encodeComponent('/1/calendars/home/')}/shared.ics',
          );
      expect(mail.invitedAddress, 'me@example.org');
    });

    test('connecting checks the password with iCloud, then keeps it', () async {
      final secrets = MemorySecretStore();
      final accounts = icloudAccounts(secrets);
      await accounts.connectICloud(
        ' Me@iCloud.example ',
        'abcd efgh ijkl mnop',
      );
      expect(accounts.accounts.single.email, 'me@icloud.example');
      expect((jsonDecode(secrets.values['accounts']!) as Map)['calendars'], [
        {
          'kind': 'icloud',
          'email': 'me@icloud.example',
          'password': 'abcd-efgh-ijkl-mnop',
        },
      ]);
    });

    test('its iCloud Mail address sends answers, with its password', () async {
      final accounts = icloudAccounts(MemorySecretStore());
      await accounts.connectICloud('me@icloud.example', 'abcd-efgh-ijkl-mnop');
      final sender = (await accounts.mailSenders()).single;
      expect(sender.account.address, 'someone@icloud.com');
      expect(sender.account.username, 'someone@icloud.com');
      expect(sender.account.server, iCloudMailServer);
      expect(sender.password, 'abcd-efgh-ijkl-mnop');
    });

    test('an iCloud Mail sender carries imap.mail.me.com', () async {
      final accounts = icloudAccounts(MemorySecretStore());
      await accounts.connectICloud('me@icloud.example', 'abcd-efgh-ijkl-mnop');
      final sender = (await accounts.mailSenders()).single;
      expect(sender.account.incoming, iCloudMailIncoming);
      expect(sender.account.incoming?.host, 'imap.mail.me.com');
    });

    test('a CalDAV account is checked with its server, then kept', () async {
      final secrets = MemorySecretStore();
      final server = MockClient((r) async {
        if (r.headers['authorization'] !=
            'Basic ${base64.encode(utf8.encode('me:secret'))}') {
          return http.Response('', 401);
        }
        return switch (r.url.path) {
          '/.well-known/caldav' => http.Response('', 404),
          '/' => http.Response(
            '$_multistatus<response><href>/</href><propstat><prop>'
            '<current-user-principal><href>/me/</href>'
            '</current-user-principal></prop></propstat></response></multistatus>',
            207,
          ),
          '/me/' => http.Response(
            '$_multistatus<response><href>/me/</href><propstat><prop>'
            '<calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">/me/</href></calendar-home-set>'
            '</prop></propstat></response></multistatus>',
            207,
          ),
          _ => http.Response('$_multistatus</multistatus>', 207),
        };
      });
      final accounts = Accounts(
        secrets: secrets,
        clients: const {},
        openBrowser: (_) async {},
        httpClient: server,
      );
      await expectLater(
        accounts.connectCalDav('https://dav.example.org', 'me', 'wrong'),
        throwsA(isA<ProviderException>()),
      );
      expect(accounts.accounts, isEmpty);
      await accounts.connectCalDav(' dav.example.org ', ' me ', 'secret');
      final account = accounts.accounts.single;
      expect(account.kind, AccountKind.caldav);
      expect(account.email, 'me');
      expect(account.server, 'https://dav.example.org/');
      final again = Accounts(
        secrets: secrets,
        clients: const {},
        openBrowser: (_) async {},
      );
      await again.load();
      expect(again.providers.single, isA<CalDavCalendarProvider>());
      expect(again.providers.single, isNot(isA<ICloudCalendarProvider>()));
      expect(again.accounts.single.server, 'https://dav.example.org/');
    });

    test('whether a CalDAV account mails cancellations is left to the '
        'server until the user chooses, and the choice is kept, also on '
        'signing in again', () async {
      final secrets = MemorySecretStore();
      final server = MockClient(
        (r) async => switch (r.url.path) {
          '/.well-known/caldav' => http.Response('', 404),
          '/' => http.Response(
            '$_multistatus<response><href>/</href><propstat><prop>'
            '<current-user-principal><href>/me/</href>'
            '</current-user-principal></prop></propstat></response></multistatus>',
            207,
            headers: {'server': 'cPanel'},
          ),
          '/me/' => http.Response(
            '$_multistatus<response><href>/me/</href><propstat><prop>'
            '<calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">/me/</href></calendar-home-set>'
            '</prop></propstat></response></multistatus>',
            207,
          ),
          _ => http.Response('$_multistatus</multistatus>', 207),
        },
      );
      Accounts open() => Accounts(
        secrets: secrets,
        clients: const {},
        openBrowser: (_) async {},
        httpClient: server,
      );
      final accounts = open();
      await accounts.connectCalDav('dav.example.org', 'me', 'secret');
      final account = accounts.accounts.single;
      expect(await accounts.mailsCancellations(account), isTrue);
      await accounts.setMailCancellations(account, false);
      expect(await accounts.mailsCancellations(account), isFalse);
      final again = open();
      await again.load();
      expect(await again.mailsCancellations(again.accounts.single), isFalse);
      await again.connectCalDav('dav.example.org', 'me', 'secret');
      expect(await again.mailsCancellations(again.accounts.single), isFalse);
    });

    test('a refused password is not kept', () async {
      final secrets = MemorySecretStore();
      final accounts = icloudAccounts(secrets);
      await expectLater(
        accounts.connectICloud('me@icloud.example', 'wrong'),
        throwsA(
          isA<ProviderException>().having((e) => e.statusCode, 'status', 401),
        ),
      );
      expect(accounts.accounts, isEmpty);
      expect(secrets.values, isEmpty);
    });
  });

  group('subscribed calendars', () {
    const feed =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nX-WR-CALNAME:Holidays\r\n'
        'BEGIN:VEVENT\r\nUID:xmas@example.org\r\n'
        'DTSTART;VALUE=DATE:20261225\r\nDTEND;VALUE=DATE:20261226\r\n'
        'SUMMARY:Christmas Day\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final server = MockClient(
      (r) async => r.url.path == '/holidays.ics'
          ? http.Response(feed, 200)
          : http.Response('<html>Sign in</html>', 200),
    );
    Accounts open(SecretStore secrets) => Accounts(
      secrets: secrets,
      clients: const {},
      openBrowser: (_) async {},
      httpClient: server,
    );

    test('a feed is checked, named by itself, kept and read again', () async {
      final secrets = MemorySecretStore();
      final accounts = open(secrets);
      await accounts.subscribe(' webcal://feeds.example.org/holidays.ics ');
      final account = accounts.accounts.single;
      expect(account.kind, AccountKind.subscription);
      expect(account.email, 'https://feeds.example.org/holidays.ics');
      expect(account.name, 'Holidays');
      final again = open(secrets);
      await again.load();
      expect(again.accounts.single.name, 'Holidays');
      final events = await again.providers.single.listEvents(
        DateTime.utc(2026, 12),
        DateTime.utc(2027),
      );
      expect(events.single.title, 'Christmas Day');
    });

    test('an address that holds no calendar is not kept', () async {
      final secrets = MemorySecretStore();
      final accounts = open(secrets);
      await expectLater(
        accounts.subscribe('https://feeds.example.org/login'),
        throwsA(isA<ProviderException>()),
      );
      expect(accounts.accounts, isEmpty);
      expect(secrets.values, isEmpty);
    });
  });

  group('mail accounts', () {
    final anderix = ServerMailAccount(
      address: 'me@example.org',
      outgoing: const MailServer(
        host: 'mail.example.org',
        port: 465,
        security: MailSecurity.tls,
      ),
      incoming: const MailServer(
        host: 'mail.example.org',
        port: 993,
        security: MailSecurity.tls,
      ),
      password: 'secret',
      calendarId: 'home',
    );

    Accounts withMail(
      SecretStore secrets, {
      Future<void> Function(MailAccount, String)? verify,
    }) => Accounts(
      secrets: secrets,
      clients: clients,
      openBrowser: (_) async {},
      verifyMail: verify ?? (_, _) async {},
    );

    test('a CalDAV meeting is cancelled by mail from the mail account with '
        'the organizer\'s address, in the invitation language', () async {
      const meeting =
          'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:plan\r\n'
          'SEQUENCE:0\r\nSUMMARY:Plan\r\nDTSTART:20261203T170000Z\r\n'
          'DTEND:20261203T173000Z\r\nORGANIZER:mailto:me@example.org\r\n'
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:ann@example.com\r\n'
          'END:VEVENT\r\nEND:VCALENDAR\r\n';
      final deleted = <String>[];
      final server = MockClient((r) async {
        return switch ((r.method, r.url.path, r.headers['depth'])) {
          (_, '/.well-known/caldav', _) => http.Response('', 404),
          ('PROPFIND', '/', _) => http.Response(
            '$_multistatus<response><href>/</href><propstat><prop>'
            '<current-user-principal><href>/me/</href>'
            '</current-user-principal></prop></propstat></response></multistatus>',
            207,
            headers: {'server': 'cPanel'},
          ),
          ('PROPFIND', '/me/', '0') => http.Response(
            '$_multistatus<response><href>/me/</href><propstat><prop>'
            '<calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">/me/</href></calendar-home-set>'
            '<calendar-user-address-set xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">mailto:me@example.org</href>'
            '</calendar-user-address-set>'
            '<schedule-outbox-URL xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">/me/outbox/</href></schedule-outbox-URL>'
            '</prop></propstat></response></multistatus>',
            207,
          ),
          ('GET', '/me/work/plan.ics', _) => http.Response(meeting, 200),
          ('DELETE', final path, _) => () {
            deleted.add(path);
            return http.Response('', 204);
          }(),
          _ => http.Response('$_multistatus</multistatus>', 207),
        };
      });
      final sent = <(String, MailAccount, String)>[];
      final accounts = Accounts(
        secrets: MemorySecretStore(),
        clients: clients,
        openBrowser: (_) async {},
        httpClient: server,
        verifyMail: (_, _) async {},
        sendMail: (message, account, password) async =>
            sent.add((message.subject, account, password)),
        invitationLocale: () => TimeLocale.de,
      );
      await accounts.addMailAccount(anderix);
      await accounts.connectCalDav('dav.example.org', 'me', 'dav-secret');
      final caldav = accounts.providers.single;
      await caldav.cancelEvent('${Uri.encodeComponent('/me/work/')}/plan.ics');
      expect(sent, hasLength(1));
      expect(sent.single.$1, 'Abgesagt: Plan');
      expect(sent.single.$2.address, 'me@example.org');
      expect(sent.single.$3, 'secret');
      expect(deleted, ['/me/work/plan.ics']);
    });

    test('a CalDAV meeting organized as a mail account\'s alias is cancelled '
        'by mail from that alias', () async {
      const meeting =
          'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:plan\r\n'
          'SEQUENCE:0\r\nSUMMARY:Plan\r\nDTSTART:20261203T170000Z\r\n'
          'DTEND:20261203T173000Z\r\nORGANIZER:mailto:dma@example.org\r\n'
          'ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:ann@example.com\r\n'
          'END:VEVENT\r\nEND:VCALENDAR\r\n';
      final deleted = <String>[];
      final server = MockClient((r) async {
        return switch ((r.method, r.url.path, r.headers['depth'])) {
          (_, '/.well-known/caldav', _) => http.Response('', 404),
          ('PROPFIND', '/', _) => http.Response(
            '$_multistatus<response><href>/</href><propstat><prop>'
            '<current-user-principal><href>/me/</href>'
            '</current-user-principal></prop></propstat></response></multistatus>',
            207,
            headers: {'server': 'cPanel'},
          ),
          ('PROPFIND', '/me/', '0') => http.Response(
            '$_multistatus<response><href>/me/</href><propstat><prop>'
            '<calendar-home-set xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">/me/</href></calendar-home-set>'
            '<calendar-user-address-set xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">mailto:me@example.org</href>'
            '<href xmlns="DAV:">mailto:dma@example.org</href>'
            '</calendar-user-address-set>'
            '<schedule-outbox-URL xmlns="urn:ietf:params:xml:ns:caldav">'
            '<href xmlns="DAV:">/me/outbox/</href></schedule-outbox-URL>'
            '</prop></propstat></response></multistatus>',
            207,
          ),
          ('GET', '/me/work/plan.ics', _) => http.Response(meeting, 200),
          ('DELETE', final path, _) => () {
            deleted.add(path);
            return http.Response('', 204);
          }(),
          _ => http.Response('$_multistatus</multistatus>', 207),
        };
      });
      final sent = <(String, MailAccount, String)>[];
      final accounts = Accounts(
        secrets: MemorySecretStore(),
        clients: clients,
        openBrowser: (_) async {},
        httpClient: server,
        verifyMail: (_, _) async {},
        sendMail: (message, account, password) async =>
            sent.add((message.subject, account, password)),
        invitationLocale: () => TimeLocale.de,
      );
      await accounts.addMailAccount(
        ServerMailAccount(
          address: anderix.address,
          outgoing: anderix.outgoing,
          incoming: anderix.incoming,
          password: anderix.password,
          calendarId: anderix.calendarId,
          aliases: const ['dma@example.org'],
        ),
      );
      await accounts.connectCalDav('dav.example.org', 'me', 'dav-secret');
      final caldav = accounts.providers.single;
      await caldav.cancelEvent('${Uri.encodeComponent('/me/work/')}/plan.ics');
      expect(sent, hasLength(1));
      expect(sent.single.$2.address, 'dma@example.org');
      expect(sent.single.$3, 'secret');
      expect(deleted, ['/me/work/plan.ics']);
    });

    test(
      'adding checks the login, then keeps it beside the calendars',
      () async {
        final secrets = stored();
        final checked = <(String, String)>[];
        final accounts = withMail(
          secrets,
          verify: (account, password) async =>
              checked.add((account.username, password)),
        );
        await accounts.load();
        await accounts.addMailAccount(anderix);
        expect(checked, [('me@example.org', 'secret')]);
        final again = withMail(secrets);
        await again.load();
        expect(again.accounts, hasLength(2));
        final kept = again.mailAccounts.single;
        expect(kept.address, 'me@example.org');
        expect(kept.outgoing.port, 465);
        expect(kept.outgoing.security, MailSecurity.tls);
        expect(kept.incoming.host, 'mail.example.org');
        expect(kept.password, 'secret');
        expect(kept.calendarId, 'home');
        expect(secrets.values.keys, ['accounts']);
      },
    );

    test('a refused login is not kept', () async {
      final secrets = MemorySecretStore();
      final accounts = withMail(
        secrets,
        verify: (_, _) async => throw const MailException(535, 'no'),
      );
      await expectLater(
        accounts.addMailAccount(anderix),
        throwsA(isA<MailException>()),
      );
      expect(accounts.mailAccounts, isEmpty);
      expect(secrets.values, isEmpty);
    });

    test('editing replaces the account with the same address', () async {
      final accounts = withMail(MemorySecretStore());
      await accounts.addMailAccount(anderix);
      await accounts.addMailAccount(
        ServerMailAccount(
          address: 'ME@example.org',
          outgoing: const MailServer(
            host: 'smtp.example.org',
            port: 587,
            security: MailSecurity.startTls,
          ),
          incoming: anderix.incoming,
          username: 'me',
          password: 'new',
        ),
      );
      final kept = accounts.mailAccounts.single;
      expect(kept.outgoing.host, 'smtp.example.org');
      expect(kept.username, 'me');
      expect(kept.calendarId, isNull);
    });

    test('its address sends answers, and can be the default', () async {
      final secrets = MemorySecretStore();
      final accounts = withMail(secrets);
      await accounts.addMailAccount(anderix);
      final sender = (await accounts.mailSenders()).single;
      expect(sender.account.address, 'me@example.org');
      expect(sender.account.server.host, 'mail.example.org');
      expect(sender.password, 'secret');
      expect(accounts.defaultReplyAddress, isNull);
      await accounts.setDefaultReplyAddress('me@example.org');
      final again = withMail(secrets);
      await again.load();
      expect(again.defaultReplyAddress, 'me@example.org');
    });

    test('a server account\'s sender carries its incoming server', () async {
      final accounts = withMail(MemorySecretStore());
      await accounts.addMailAccount(anderix);
      final sender = (await accounts.mailSenders()).single;
      expect(sender.account.incoming, anderix.incoming);
    });

    ServerMailAccount withAliases(List<String> aliases) => ServerMailAccount(
      address: 'david@anderix.com',
      outgoing: anderix.outgoing,
      incoming: anderix.incoming,
      username: 'david',
      password: 'secret',
      aliases: aliases,
    );

    test('aliases are saved trimmed and lower case and read back', () async {
      final secrets = MemorySecretStore();
      final accounts = withMail(secrets);
      await accounts.addMailAccount(
        withAliases([
          ' DMA@Anderix.com ',
          'dma@anderix.com',
          'David@Anderix.com',
          '  ',
          'info@anderix.com',
        ]),
      );
      final again = withMail(secrets);
      await again.load();
      expect(again.mailAccounts.single.aliases, [
        'dma@anderix.com',
        'info@anderix.com',
      ]);
      expect(again.ownerOf('DMA@anderix.com'), 'david@anderix.com');
      expect(again.ownerOf('David@Anderix.com'), 'david@anderix.com');
      expect(again.ownerOf('other@anderix.com'), isNull);
    });

    test(
      'each alias sends from its own address with the account\'s login',
      () async {
        final accounts = withMail(MemorySecretStore());
        await accounts.addMailAccount(withAliases(['dma@anderix.com']));
        final senders = await accounts.mailSenders();
        expect(
          [for (final s in senders) s.account.address],
          ['david@anderix.com', 'dma@anderix.com'],
        );
        final alias = senders.last;
        expect(alias.account.username, 'david');
        expect(alias.account.server.host, 'mail.example.org');
        expect(alias.account.incoming, anderix.incoming);
        expect(alias.password, 'secret');
      },
    );

    test('its inbox is watched only when asked, and that is kept', () async {
      final secrets = MemorySecretStore();
      final accounts = withMail(secrets);
      await accounts.addMailAccount(anderix);
      expect(accounts.mailAccounts.single.watchInbox, isFalse);
      await accounts.watchInbox('me@example.org', true);
      await accounts.watchInbox('me@icloud.com', true);
      final again = withMail(secrets);
      await again.load();
      expect(again.mailAccounts.single.watchInbox, isTrue);
      expect(again.watchedICloudInboxes, {'me@icloud.com'});
      await again.watchInbox('me@icloud.com', false);
      expect(again.watchedICloudInboxes, isEmpty);
    });

    test('removing forgets it and its default', () async {
      final secrets = MemorySecretStore();
      final accounts = withMail(secrets);
      await accounts.addMailAccount(anderix);
      await accounts.setDefaultReplyAddress('me@example.org');
      await accounts.removeMailAccount(accounts.mailAccounts.single);
      expect(accounts.mailAccounts, isEmpty);
      expect(accounts.defaultReplyAddress, isNull);
      final again = withMail(secrets);
      await again.load();
      expect(again.mailAccounts, isEmpty);
    });
  });

  test('disconnecting a Google account revokes its grant at Google', () async {
    final sent = <http.Request>[];
    final accounts = await loaded(
      stored(),
      clients: clients,
      httpClient: MockClient((request) async {
        sent.add(request);
        return http.Response('{}', 200);
      }),
    );
    expect(await accounts.disconnect(accounts.accounts.first), isTrue);
    expect(sent.single.url, Uri.parse('https://oauth2.googleapis.com/revoke'));
    expect(Uri.splitQueryString(sent.single.body), {'token': 'r'});
  });

  test(
    'a Google account is forgotten even when Google cannot be reached',
    () async {
      final secrets = stored();
      final accounts = await loaded(
        secrets,
        clients: clients,
        httpClient: MockClient(
          (_) async => throw http.ClientException('offline'),
        ),
      );
      expect(await accounts.disconnect(accounts.accounts.first), isFalse);
      expect(
        [
          for (final a in (await loaded(secrets, clients: clients)).accounts)
            a.email,
        ],
        ['me@contoso.com'],
      );
    },
  );

  test('disconnecting a Microsoft account asks nothing of Microsoft', () async {
    final accounts = await loaded(
      stored(),
      clients: clients,
      httpClient: MockClient((request) async => fail('sent ${request.url}')),
    );
    expect(await accounts.disconnect(accounts.accounts.last), isTrue);
    expect(accounts.accounts.single.email, 'me@example.com');
  });

  test(
    'a store that keeps only the last key written still keeps every account',
    () async {
      final secrets = LastKeyOnlyStore()
        ..values['accounts'] = stored().values['accounts']!;
      final accounts = await loaded(secrets, clients: clients);
      await accounts.disconnect(accounts.accounts.first);
      expect((await loaded(secrets, clients: clients)).accounts, hasLength(1));
    },
  );
}

/// Behaves as the Linux keyring plugin does: each write replaces
/// everything stored with the one key written.
class LastKeyOnlyStore extends MemorySecretStore {
  @override
  Future<void> write(String key, String value) async => values
    ..clear()
    ..[key] = value;
}

void donePageTests() {
  final l = lookupAppLocalizations(const Locale('de'));

  test('the sign-in page says the user can close it', () {
    final page = signInDonePage(l, returnLink: false);
    expect(page, contains(l.signedInClose));
    expect(page, isNot(contains('com.excelano.unitempo://')));
  });

  test('on a phone it links back to the app', () {
    final page = signInDonePage(l, returnLink: true);
    expect(page, contains('href="com.excelano.unitempo://signed-in"'));
    expect(page, contains(l.returnToApp));
    expect(page, contains('charset="utf-8"'));
  });
}

void playServicesTests() {
  late FakeGooglePlay play;
  late List<http.Request> sent;
  var refused = <String>{};
  var refusesRevocation = false;

  http.Client google() => MockClient((request) async {
    sent.add(request);
    if (request.url.host == 'oauth2.googleapis.com') {
      return http.Response(
        refusesRevocation ? '{}' : '',
        refusesRevocation ? 503 : 200,
      );
    }
    final token = request.headers['authorization']?.substring(7);
    if (refused.contains(token)) return http.Response('{}', 401);
    final owner = token
        ?.replaceFirst('token-', '')
        .replaceFirst('-renewed', '');
    return http.Response(
      jsonEncode({
        'items': [
          {'id': owner, 'primary': true, 'accessRole': 'owner'},
        ],
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  setUp(() {
    play = FakeGooglePlay();
    sent = [];
    refused = {};
    refusesRevocation = false;
  });

  Future<Accounts> loaded(SecretStore secrets) async {
    final accounts = Accounts(
      secrets: secrets,
      clients: {
        AccountKind.microsoft: MicrosoftCalendarProvider.oauthClient(
          clientId: 'id',
        ),
      },
      openBrowser: (_) async => fail('no browser on Play services'),
      httpClient: google(),
      googlePlay: play,
    );
    await accounts.load();
    return accounts;
  }

  MemorySecretStore storing(List<Map<String, Object?>> calendars) =>
      MemorySecretStore()
        ..values['accounts'] = jsonEncode({'calendars': calendars});

  List<Object?> storedCalendars(MemorySecretStore secrets) =>
      (jsonDecode(secrets.values['accounts']!) as Map)['calendars'] as List;

  GoogleCalendarProvider providerOf(Accounts accounts, String email) =>
      accounts.accounts.firstWhere((a) => a.email == email).provider
          as GoogleCalendarProvider;

  test('connecting stores the address and no tokens', () async {
    final secrets = MemorySecretStore();
    final accounts = await loaded(secrets);
    await accounts.connect(AccountKind.google);
    expect(play.calls.first, 'authorize - prompt=true');
    expect(storedCalendars(secrets), [
      {'kind': 'google', 'email': 'me@gmail.com'},
    ]);
  });

  test('the device\'s own name for the account is the one kept', () async {
    play.accountName = 'Me@googlemail.com';
    final secrets = MemorySecretStore();
    final accounts = await loaded(secrets);
    await accounts.connect(AccountKind.google);
    expect(storedCalendars(secrets), [
      {'kind': 'google', 'email': 'Me@googlemail.com'},
    ]);
    expect(
      await providerOf(accounts, 'Me@googlemail.com').primaryCalendarId(),
      'me@gmail.com',
    );
    expect(play.calls.last, 'authorize Me@googlemail.com prompt=false');
  });

  test('each account asks for its own token without a prompt', () async {
    play.grants.addAll({
      'a@gmail.com': 'token-a@gmail.com',
      'b@gmail.com': 'token-b@gmail.com',
    });
    final accounts = await loaded(
      storing([
        {'kind': 'google', 'email': 'a@gmail.com'},
        {'kind': 'google', 'email': 'b@gmail.com'},
      ]),
    );
    expect(
      await providerOf(accounts, 'a@gmail.com').primaryCalendarId(),
      'a@gmail.com',
    );
    expect(
      await providerOf(accounts, 'b@gmail.com').primaryCalendarId(),
      'b@gmail.com',
    );
    expect(
      [for (final r in sent) r.headers['authorization']],
      ['Bearer token-a@gmail.com', 'Bearer token-b@gmail.com'],
    );
    expect(play.calls, [
      'authorize a@gmail.com prompt=false',
      'authorize b@gmail.com prompt=false',
    ]);
  });

  test('no grant reads as an error', () async {
    final accounts = await loaded(
      storing([
        {'kind': 'google', 'email': 'a@gmail.com'},
      ]),
    );
    await expectLater(
      providerOf(accounts, 'a@gmail.com').primaryCalendarId(),
      throwsA(
        isA<OAuthException>().having((e) => e.code, 'code', 'not_authorized'),
      ),
    );
    expect(sent, isEmpty);
  });

  test('a rejected token is cleared', () async {
    play.grants['a@gmail.com'] = 'token-a@gmail.com';
    refused = {'token-a@gmail.com'};
    final accounts = await loaded(
      storing([
        {'kind': 'google', 'email': 'a@gmail.com'},
      ]),
    );
    expect(
      await providerOf(accounts, 'a@gmail.com').primaryCalendarId(),
      'a@gmail.com',
    );
    expect(play.calls, [
      'authorize a@gmail.com prompt=false',
      'clear token-a@gmail.com',
      'authorize a@gmail.com prompt=false',
    ]);
  });

  test('a refused token whose grant is gone reads as an error', () async {
    play
      ..grants['a@gmail.com'] = 'token-a@gmail.com'
      ..grantGoneOnClear = true;
    refused = {'token-a@gmail.com'};
    final accounts = await loaded(
      storing([
        {'kind': 'google', 'email': 'a@gmail.com'},
      ]),
    );
    await expectLater(
      providerOf(accounts, 'a@gmail.com').primaryCalendarId(),
      throwsA(
        isA<OAuthException>().having((e) => e.code, 'code', 'not_authorized'),
      ),
    );
  });

  test('a token is asked for once and used until Google refuses it', () async {
    play.grants['a@gmail.com'] = 'token-a@gmail.com';
    final accounts = await loaded(
      storing([
        {'kind': 'google', 'email': 'a@gmail.com'},
      ]),
    );
    final provider = providerOf(accounts, 'a@gmail.com');
    await provider.primaryCalendarId();
    await provider.primaryCalendarId();
    expect(play.calls, ['authorize a@gmail.com prompt=false']);
    refused = {'token-a@gmail.com'};
    await provider.primaryCalendarId();
    expect(play.calls, [
      'authorize a@gmail.com prompt=false',
      'clear token-a@gmail.com',
      'authorize a@gmail.com prompt=false',
    ]);
  });

  test('a grant the chooser gave after Android restarted the app is '
      'connected', () async {
    play.lateGrant = (token: 'token-me@gmail.com', account: 'me@gmail.com');
    final secrets = MemorySecretStore();
    final accounts = await loaded(secrets);
    expect([for (final a in accounts.accounts) a.email], ['me@gmail.com']);
    expect(storedCalendars(secrets), [
      {'kind': 'google', 'email': 'me@gmail.com'},
    ]);
  });

  test('a grant from the old browser sign-in is revoked once and its tokens '
      'dropped', () async {
    play.grants['a@gmail.com'] = 'token-a@gmail.com';
    final secrets = storing([
      {
        'kind': 'google',
        'email': 'a@gmail.com',
        'tokens': OAuthTokens(
          accessToken: 'old',
          refreshToken: 'r',
          expiresAt: DateTime.utc(2000),
        ).toJson(),
      },
    ]);
    final accounts = await loaded(secrets);
    await accounts.staleGrantsRevoked;
    final revoked = sent.where((r) => r.url.host == 'oauth2.googleapis.com');
    expect(revoked.single.bodyFields, {'token': 'r'});
    expect(storedCalendars(secrets), [
      {'kind': 'google', 'email': 'a@gmail.com'},
    ]);
  });

  test('an old grant Google could not revoke keeps its tokens for the next '
      'start', () async {
    refusesRevocation = true;
    final secrets = storing([
      {
        'kind': 'google',
        'email': 'a@gmail.com',
        'tokens': OAuthTokens(
          accessToken: 'old',
          refreshToken: 'r',
          expiresAt: DateTime.utc(2000),
        ).toJson(),
      },
    ]);
    final accounts = await loaded(secrets);
    await accounts.staleGrantsRevoked;
    expect((storedCalendars(secrets).single! as Map)['tokens'], isNotNull);
  });

  test('stored tokens are ignored', () async {
    play.grants['a@gmail.com'] = 'token-a@gmail.com';
    final secrets = storing([
      {
        'kind': 'google',
        'email': 'a@gmail.com',
        'tokens': OAuthTokens(
          accessToken: 'old',
          refreshToken: 'r',
          expiresAt: DateTime.utc(2000),
        ).toJson(),
      },
    ]);
    final accounts = await loaded(secrets);
    await accounts.staleGrantsRevoked;
    sent.clear();
    await providerOf(accounts, 'a@gmail.com').primaryCalendarId();
    expect(sent.single.headers['authorization'], 'Bearer token-a@gmail.com');
    await accounts.connect(AccountKind.google);
    expect(storedCalendars(secrets), [
      {'kind': 'google', 'email': 'a@gmail.com'},
      {'kind': 'google', 'email': 'me@gmail.com'},
    ]);
  });

  test('disconnect revokes the grant', () async {
    play.grants['a@gmail.com'] = 'token-a@gmail.com';
    final secrets = storing([
      {'kind': 'google', 'email': 'a@gmail.com'},
    ]);
    final accounts = await loaded(secrets);
    final account = accounts.accounts.single;
    expect(accounts.revokesOnDisconnect(account), isTrue);
    expect(await accounts.disconnect(account), isTrue);
    expect(play.calls, ['revoke a@gmail.com']);
    expect(storedCalendars(secrets), isEmpty);
  });

  test('a cancelled chooser adds nothing', () async {
    play.cancelChooser = true;
    final secrets = MemorySecretStore();
    final accounts = await loaded(secrets);
    await expectLater(
      accounts.connect(AccountKind.google),
      throwsA(isA<OAuthException>().having((e) => e.code, 'code', 'cancelled')),
    );
    expect(accounts.accounts, isEmpty);
  });

  test('without Play services Google cannot be connected', () async {
    play.isAvailable = false;
    final accounts = await loaded(MemorySecretStore());
    expect(accounts.googlePlayAvailable, isFalse);
    expect(accounts.canConnect(AccountKind.google), isFalse);
    expect(accounts.canConnect(AccountKind.microsoft), isTrue);
  });
}

void signInSheetTests() {
  final google = GoogleCalendarProvider.oauthClient(
    clientId: '123-abc.apps.googleusercontent.com',
    ios: true,
  );
  final server = MockClient((request) async {
    if (request.url.host == 'oauth2.googleapis.com') {
      final form = Uri.splitQueryString(request.body);
      expect(form['redirect_uri'], google.redirectUri.toString());
      expect(form.containsKey('client_secret'), isFalse);
      return http.Response(
        jsonEncode({
          'access_token': 'access-1',
          'refresh_token': 'refresh-1',
          'expires_in': 3600,
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    return http.Response(
      jsonEncode({
        'items': [
          {'id': 'me@example.com', 'primary': true, 'accessRole': 'owner'},
        ],
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  });

  Accounts sheetAccounts(
    SecretStore secrets,
    Future<Uri> Function(Uri url, Uri redirect) authenticate,
  ) => Accounts(
    secrets: secrets,
    clients: {AccountKind.google: google},
    openBrowser: (_) async => fail('no browser with a sign-in sheet'),
    httpClient: server,
    authenticateInSheet: authenticate,
  );

  test('connecting signs in through the sheet and keeps the tokens', () async {
    final secrets = MemorySecretStore();
    Uri? watched;
    final accounts = sheetAccounts(secrets, (url, redirect) async {
      watched = redirect;
      expect(url.queryParameters['redirect_uri'], redirect.toString());
      return redirect.replace(
        queryParameters: {
          'code': 'code-1',
          'state': url.queryParameters['state']!,
        },
      );
    });
    await accounts.connect(AccountKind.google);
    expect(watched, google.redirectUri);
    expect([for (final a in accounts.accounts) a.email], ['me@example.com']);
    expect(accounts.accounts.single.tokens?.refreshToken, 'refresh-1');
    expect(secrets.values['accounts'], contains('refresh-1'));
  });

  test('closing the sheet connects nothing', () async {
    final accounts = sheetAccounts(
      MemorySecretStore(),
      (url, redirect) async => throw const OAuthException('cancelled'),
    );
    await expectLater(
      accounts.connect(AccountKind.google),
      throwsA(isA<OAuthException>().having((e) => e.code, 'code', 'cancelled')),
    );
    expect(accounts.accounts, isEmpty);
  });
}
