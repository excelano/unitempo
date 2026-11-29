// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:unitempo_core/unitempo_core.dart';

import 'accounts/accounts.dart';
import 'l10n/app_localizations.dart';
import 'language.dart';
import 'state/calendar_store.dart';
import 'state/invitations.dart';
import 'state/locator.dart';
import 'state/settings.dart';
import 'ui/days.dart';
import 'ui/home_page.dart';

const appName = 'Unitempo';

typedef Clock = DateTime Function();

/// The app's navigator and messenger, for what arrives from outside a
/// screen, such as an invitation file another app opens.
final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

/// What every screen reads: preferences, the daylight guide's locator,
/// events, the device's zone and the clock.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.settings,
    required this.locator,
    required this.accounts,
    required this.store,
    required this.invitations,
    required this.deviceZone,
    required this.clock,
    required super.child,
  });

  final Settings settings;
  final Locator locator;
  final Accounts accounts;
  final CalendarStore store;
  final Invitations invitations;
  final String deviceZone;
  final Clock clock;

  DateTime nowUtc() => clock().toUtc();

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      settings != oldWidget.settings ||
      locator != oldWidget.locator ||
      accounts != oldWidget.accounts ||
      store != oldWidget.store ||
      invitations != oldWidget.invitations ||
      deviceZone != oldWidget.deviceZone;
}

class UnitempoApp extends StatelessWidget {
  const UnitempoApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        locale: settings.appLocale ?? environmentLanguage,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const HomePage(),
      ),
    );
  }
}

ThemeData _theme(Brightness brightness) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF2B6CB0),
    brightness: brightness,
  ),
);

extension AppContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);

  /// The app language as the time core's locale.
  TimeLocale get timeLocale => Localizations.localeOf(this).languageCode == 'de'
      ? TimeLocale.de
      : TimeLocale.en;

  /// The language of what is sent to attendees.
  TimeLocale get invitationLocale =>
      AppScope.of(this).settings.invitationLocale ?? timeLocale;

  /// The weekday weeks start on: the setting, or else the language's own
  /// first day of the week.
  int get firstWeekday =>
      AppScope.of(this).settings.firstDayOfWeek ??
      switch (MaterialLocalizations.of(this).firstDayOfWeekIndex) {
        0 => DateTime.sunday,
        final index => index,
      };

  /// Whether local times are shown beside UTC.
  bool get showLocalTime => AppScope.of(this).settings.showLocalTime;

  /// The views' days: local ones in the device's zone, or UTC days.
  DayFrame get dayFrame {
    final scope = AppScope.of(this);
    return scope.settings.localDays
        ? DayFrame.local(scope.deviceZone)
        : const DayFrame.utc();
  }

  /// A window narrower than 600 logical pixels, laid out for a phone.
  bool get isPhone => MediaQuery.sizeOf(this).width < 600;
}
