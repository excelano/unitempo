// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

/// Whether [text] holds HTML tags, as Google Calendar and Outlook write a
/// description.
bool looksLikeHtml(String text) => text.contains(_tag);

/// [html] as the text it shows: a line for each break, paragraph, block
/// and list item, and a link's address beside its words.
String htmlText(String html) => _shown(html)
    .replaceAll(
      RegExp(
        r'<br\s*/?>|<(p|ul|ol)\b[^>]*>|</(p|div|li|h\d)>',
        caseSensitive: false,
      ),
      '\n',
    )
    .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '- ')
    .replaceAllMapped(
      _anchor,
      (m) => m[1] == _plain(m[2]!) ? m[1]! : '${_plain(m[2]!)} (${m[1]})',
    )
    .replaceAll(_tag, '')
    .replaceAllMapped(RegExp(r'&(#\d+|\w+);'), (m) => _entity(m[1]!) ?? m[0]!);

/// Whether [html] has formatting that its [htmlText] loses: emphasis,
/// lists, tables, headings, images, or a link whose words are not its
/// address.
bool isFormatted(String html) {
  final shown = _shown(html);
  return shown.contains(_formatting) ||
      _anchor.allMatches(shown).any((m) => m[1] != _plain(m[2]!));
}

String _shown(String html) => html.replaceAll(_hidden, '');

String _plain(String html) => html.replaceAll(_tag, '').trim();

final _tag = RegExp(r'</?[a-zA-Z][^>]*>');
final _hidden = RegExp(
  r'<head\b.*?</head>|<style\b.*?</style>|<!--.*?-->',
  caseSensitive: false,
  dotAll: true,
);
final _anchor = RegExp(
  r'<a\s[^>]*href="([^"]*)"[^>]*>(.*?)</a>',
  caseSensitive: false,
  dotAll: true,
);
final _formatting = RegExp(
  r'<(b|strong|i|em|u|s|ul|ol|table|h[1-6]|img)\b',
  caseSensitive: false,
);

String? _entity(String name) => switch (name) {
  'amp' => '&',
  'lt' => '<',
  'gt' => '>',
  'quot' => '"',
  'apos' => "'",
  'nbsp' => ' ',
  _ when name.startsWith('#') => String.fromCharCode(
    int.parse(name.substring(1)),
  ),
  _ => null,
};
