// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:test/test.dart';
import 'package:unitempo_core/unitempo_core.dart';

void main() {
  test('hex colours as the services write them, made opaque', () {
    expect(parseCalendarColor('#9fe1e7'), 0xFF9FE1E7);
    expect(parseCalendarColor('#FF2968FF'), 0xFFFF2968);
    expect(parseCalendarColor('#FF296880'), 0xFFFF2968);
    expect(parseCalendarColor('#abc'), 0xFFAABBCC);
    expect(parseCalendarColor('  #0B8043 '), 0xFF0B8043);
  });

  test('CSS colour names, as RFC 7986 writes COLOR', () {
    expect(parseCalendarColor('turquoise'), 0xFF40E0D0);
    expect(parseCalendarColor('RebeccaPurple'), 0xFF663399);
    expect(parseCalendarColor('red'), 0xFFFF0000);
  });

  test('no colour where there is none to read', () {
    for (final text in [null, '', 'auto', '#12', '#zzzzzz', 'notacolour']) {
      expect(parseCalendarColor(text), isNull, reason: '$text');
    }
  });
}
