import 'package:flutter/services.dart';

/// One gate for app actions and Prism controls, including drag and wheel ticks.
abstract final class PrismFeedback {
  static bool enabled = true;
  static final _clock = Stopwatch()..start();
  static int _last = -100;
  static void selectionClick() {
    final ms = _clock.elapsedMilliseconds;
    if (!enabled || ms - _last < 65) return;
    _last = ms;
    HapticFeedback.selectionClick();
  }

  static void mediumImpact() {
    if (!enabled) return;
    _last = _clock.elapsedMilliseconds;
    HapticFeedback.mediumImpact();
  }
}
