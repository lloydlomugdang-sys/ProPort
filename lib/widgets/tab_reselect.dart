import 'package:flutter/widgets.dart';

import 'motion.dart';

/// Tapping the tab you are already on scrolls that tab back to the top,
/// like most phone apps.
abstract final class TabReselect {
  /// The tab that was tapped again, with a counter so tapping the same tab
  /// twice still notifies.
  static final ValueNotifier<(int, int)> signal = ValueNotifier((-1, 0));

  static void fire(int tab) => signal.value = (tab, signal.value.$2 + 1);

  /// Scrolls [controller] to the top, or jumps there with reduced motion.
  static void scrollToTop(BuildContext context, ScrollController controller) {
    if (!controller.hasClients || controller.offset <= 0) return;
    if (Motion.reduced(context)) {
      controller.jumpTo(0);
    } else {
      controller.animateTo(0, duration: Motion.medium, curve: Motion.move);
    }
  }
}
