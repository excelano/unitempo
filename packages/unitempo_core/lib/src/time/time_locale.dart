// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

enum TimeLocale {
  en(
    months: [
      'January', 'February', 'March', 'April', 'May', 'June', //
      'July', 'August', 'September', 'October', 'November', 'December',
    ],
    shortMonths: [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ],
    weekdays: [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
      'Friday', 'Saturday', 'Sunday',
    ],
    shortWeekdays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  ),
  de(
    months: [
      'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', //
      'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember',
    ],
    shortMonths: [
      'Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez',
    ],
    weekdays: [
      'Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', //
      'Freitag', 'Samstag', 'Sonntag',
    ],
    shortWeekdays: ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'],
  );

  const TimeLocale({
    required this.months,
    required this.shortMonths,
    required this.weekdays,
    required this.shortWeekdays,
  });

  final List<String> months;
  final List<String> shortMonths;
  final List<String> weekdays;
  final List<String> shortWeekdays;

  String month(int month) => months[month - 1];
  String shortMonth(int month) => shortMonths[month - 1];
  String weekday(int weekday) => weekdays[weekday - 1];
  String shortWeekday(int weekday) => shortWeekdays[weekday - 1];
}
