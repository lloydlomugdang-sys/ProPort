import 'package:flutter/services.dart';

/// Short vibrations that confirm what just happened. One place, so every
/// screen uses the same strength for the same kind of moment.
abstract final class AppHaptics {
  /// Switches, chips, tabs and other small selections.
  static void selection() => HapticFeedback.selectionClick();

  /// Opening a menu or pressing a main button such as +.
  static void tap() => HapticFeedback.lightImpact();

  /// Something was saved, uploaded or exported.
  static void success() => HapticFeedback.mediumImpact();

  /// A form could not be sent or an action failed.
  static void error() => HapticFeedback.heavyImpact();

  /// The student confirmed a delete.
  static void destructive() => HapticFeedback.heavyImpact();
}
