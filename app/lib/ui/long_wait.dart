// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// [notice] in place of [child] once [waiting] has lasted a second, so a
/// quick read or save shows nothing.
class LongWait extends StatefulWidget {
  const LongWait({
    super.key,
    required this.waiting,
    required this.notice,
    required this.child,
  });

  final bool waiting;
  final Widget notice, child;

  @override
  State<LongWait> createState() => _LongWaitState();
}

class _LongWaitState extends State<LongWait> {
  Timer? _timer;
  var _long = false;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(LongWait old) {
    super.didUpdateWidget(old);
    if (old.waiting != widget.waiting) _follow();
  }

  void _follow() {
    _timer?.cancel();
    _long = false;
    if (widget.waiting) {
      _timer = Timer(
        const Duration(seconds: 1),
        () => setState(() => _long = true),
      );
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _long ? widget.notice : widget.child;
}
