import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

/// CR-22.5.3 / CR-27.4 – unexpected errors. Release builds send them to
/// Firebase Crashlytics without names, emails or ID numbers: no user id is
/// ever set, and the text of every error is cleaned of email addresses,
/// phone numbers and long numbers before it leaves the phone. Debug builds
/// only print to the device log (collection stays off, see the manifest).
class CrashReport {
  CrashReport._();

  static bool get _on => kReleaseMode && Firebase.apps.isNotEmpty;

  /// Called once Firebase is ready (Bootstrap).
  static Future<void> start() async {
    if (Firebase.apps.isEmpty) return;
    try {
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(kReleaseMode);
    } catch (_) {}
  }

  /// Removes personal data from an error text (CR-27.4.1, CR-27.5.2).
  static String scrub(String text) => text
      .replaceAll(RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'), '<email>')
      .replaceAll(RegExp(r'(\+?88)?01[3-9]\d{8}'), '<phone>')
      .replaceAll(RegExp(r'\b\d{6,}\b'), '<number>')
      .replaceAll(RegExp(r'\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b', caseSensitive: false), '<id>');

  static void record(Object error, StackTrace? stack, {String? reason, bool fatal = false}) {
    if (!kReleaseMode) {
      debugPrint('DIU Pulse error${reason == null ? '' : ' ($reason)'}: $error');
      if (stack != null) debugPrintStack(stackTrace: stack, maxFrames: 12);
    }
    if (!_on) return;
    unawaited(FirebaseCrashlytics.instance
        .recordError(scrub('$error'), stack, reason: reason == null ? null : scrub(reason), fatal: fatal)
        .catchError((_) {}));
  }
}
