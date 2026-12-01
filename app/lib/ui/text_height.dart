// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'package:flutter/widgets.dart';

/// How tall [text] is drawn in [style], at the user's text size, laid out
/// in [width].
double textHeight(
  BuildContext context,
  String text,
  TextStyle? style, {
  double width = double.infinity,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: Directionality.of(context),
  )..layout(maxWidth: width);
  final height = painter.height;
  painter.dispose();
  return height;
}
