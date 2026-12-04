import 'package:flutter/material.dart';

import 'motion.dart';

/// A number that rolls up (or down) to its new value when it changes, so a
/// count going from 4 to 5 after an upload reads as a change. The first
/// value shows right away, without animating.
class CountUpText extends StatefulWidget {
  const CountUpText(this.value, {super.key, this.style});

  final int value;
  final TextStyle? style;

  @override
  State<CountUpText> createState() => _CountUpTextState();
}

class _CountUpTextState extends State<CountUpText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Motion.medium,
    value: 1,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _ctrl,
    curve: Motion.enter,
  );
  late int _from = widget.value;

  @override
  void didUpdateWidget(CountUpText old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _from = old.value;
      if (Motion.reduced(context)) {
        _ctrl.value = 1;
      } else {
        _ctrl.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, _) {
        final shown = (_from + (widget.value - _from) * _t.value).round();
        // Fades the old digits out as the new ones come in.
        final changing = _ctrl.isAnimating;
        return Semantics(
          value: '${widget.value}',
          excludeSemantics: true,
          child: Transform.translate(
            offset: Offset(0, changing ? 4 * (1 - _t.value) : 0),
            child: Text('$shown', style: widget.style),
          ),
        );
      },
    );
  }
}
