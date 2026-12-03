// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/src/providers/html_text.dart';

void main() {
  group('the text of HTML', () {
    test('breaks lines where the HTML does', () {
      expect(
        htmlText('Agenda:<br>1. Numbers<p>Draft</p><div>Plan</div>'),
        'Agenda:\n1. Numbers\nDraft\nPlan\n',
      );
      expect(
        htmlText('Before<ul><li>One</li><li>Two</li></ul>'),
        'Before\n- One\n- Two\n',
      );
    });

    test('keeps a link\'s address beside its words', () {
      expect(
        htmlText('<a href="https://docs.example.com/d">the plan</a>'),
        'the plan (https://docs.example.com/d)',
      );
      expect(
        htmlText('<a href="https://x.example.com">https://x.example.com</a>'),
        'https://x.example.com',
      );
    });

    test('reads entities and leaves out what is not shown', () {
      expect(htmlText('a&nbsp;&amp;&#8364;&lt;b&gt;'), 'a &€<b>');
      expect(
        htmlText(
          '<html><head><meta charset="utf-8"><style>P {margin:0;}</style>'
          '</head><body><!-- note --><div style="font-size:12pt">Hi</div>'
          '</body></html>',
        ),
        'Hi\n',
      );
    });
  });

  group('formatting', () {
    test('that plain text carries is none', () {
      expect(isFormatted('Agenda'), isFalse);
      expect(
        isFormatted(
          '<html><head><style>P {margin:0;}</style></head><body>'
          '<div class="PlainText" style="font-family:Calibri">Agenda<br>'
          '<span style="color:#000">Numbers</span></div><p>Draft</p>'
          '<a href="https://meet.example.com/x">https://meet.example.com/x</a>'
          '</body></html>',
        ),
        isFalse,
      );
    });

    test('that plain text loses is some', () {
      for (final html in [
        '<b>Agenda</b>',
        '<strong>Agenda</strong>',
        '<i>Agenda</i>',
        '<u>Agenda</u>',
        '<ul><li>One</li></ul>',
        '<table><tr><td>1</td></tr></table>',
        '<h2>Agenda</h2>',
        '<a href="https://docs.example.com/d">the plan</a>',
      ]) {
        expect(isFormatted(html), isTrue, reason: html);
      }
    });
  });
}
