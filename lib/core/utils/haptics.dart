import 'package:flutter/services.dart';

/// Touch haptics (spec 10). Every call checks the person's "Touch haptics"
/// switch, so screens never need to. Never used on scrolling or in loops,
/// and always paired with something visible.
class Haptics {
  Haptics._();

  /// Updated from the notification preferences whenever they load/change.
  static bool enabled = true;

  /// Tabs, toggles, chips, dropdown choice, pull-to-refresh start.
  static void tap() {
    if (enabled) HapticFeedback.selectionClick();
  }

  /// Interested star.
  static void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  /// Event published, account created, password changed.
  static void success() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  /// Confirming a delete, sign out of all devices.
  static void heavy() {
    if (enabled) HapticFeedback.heavyImpact();
  }

  /// Form error after pressing a button (once per attempt, never while typing).
  static void error() {
    if (enabled) HapticFeedback.vibrate();
  }
}
