import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app_update.dart';
import 'crash_report.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../firebase_options.dart';
import '../config/env.dart';
import 'secure_session_storage.dart';

/// Result of start-up, used by the System check screen and the root widget.
class BootReport {
  const BootReport({
    required this.live,
    this.supabaseReady = false,
    this.firebaseReady = false,
    this.supabaseError,
    this.firebaseError,
    this.updateRequired = false,
    this.minVersion,
    this.storeUrl,
    this.update,
  });

  final bool live;
  final bool supabaseReady;
  final bool firebaseReady;
  final String? supabaseError;
  final String? firebaseError;

  /// Spec 8.3 – the app version is below app_config.min_app_version.
  final bool updateRequired;
  final String? minVersion;
  final String? storeUrl;

  /// CR-25 – the update settings read at start (null offline).
  final UpdateConfig? update;
}

/// Start-up order from spec 15.1. Each step is guarded so that one failing
/// service never stops the app from opening.
class Bootstrap {
  Bootstrap._();

  static bool get supabaseInitialized {
    try {
      Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Firebase must be ready before FCM is used (step 2).
  static Future<String?> ensureFirebase() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      }
      await CrashReport.start();
      return null;
    } catch (e) {
      debugPrint('Firebase init failed: $e');
      return '$e';
    }
  }

  /// Supabase with the encrypted session store (step 3).
  static Future<String?> ensureSupabase() async {
    if (!Env.hasBackend) return 'No Supabase project configured for this build.';
    try {
      await Supabase.initialize(
        url: Env.supabaseUrl,
        publishableKey: Env.supabasePublishableKey,
        authOptions: const FlutterAuthClientOptions(
          localStorage: SecureSessionStorage(),
          pkceAsyncStorage: SecureAsyncStorage(),
          // Codes are typed into the app – no deep links are used.
          detectSessionInUri: false,
        ),
        debug: false,
      );
      return null;
    } catch (e) {
      debugPrint('Supabase init failed: $e');
      return '$e';
    }
  }

  /// Extra start-up work registered by features (e.g. notification channels).
  static final List<Future<void> Function()> startupSteps = [];

  /// Compares the installed version with app_config.min_app_version. Never
  /// blocks start-up when offline (spec 8.3).
  static Future<(bool, String?, String?, UpdateConfig?)> _versionCheck() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final rows = await Supabase.instance.client
          .from('app_config')
          .select('key, value')
          .inFilter('key', UpdateConfig.keys)
          .timeout(const Duration(seconds: 4));
      final map = <String, Object?>{for (final r in rows) r['key'] as String: r['value']};
      final update = UpdateConfig.fromConfig(map);
      final min = update.minVersion;
      if (min == null) return (false, null, null, update);
      return (compareVersions(info.version, min) < 0, min, update.playStoreUrl, update);
    } catch (_) {
      return (false, null, null, null);
    }
  }

  /// Compares "1.2.10" style versions: negative when [a] is older than [b].
  static int compareVersions(String a, String b) {
    List<int> parts(String v) => v.split('+').first.split('.').map((x) => int.tryParse(x) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d;
    }
    return 0;
  }

  static Future<BootReport> run(bool live) async {
    final minSplash = Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!live) {
      await minSplash;
      return const BootReport(live: false);
    }
    final fbError = await ensureFirebase();
    final sbError = await ensureSupabase();
    for (final step in startupSteps) {
      try {
        await step();
      } catch (e) {
        debugPrint('Start-up step failed: $e');
      }
    }
    final (required, minVersion, storeUrl, update) =
        sbError == null ? await _versionCheck() : (false, null, null, null);
    await minSplash;
    return BootReport(
      live: true,
      firebaseReady: fbError == null,
      supabaseReady: sbError == null,
      firebaseError: fbError,
      supabaseError: sbError,
      updateRequired: required,
      minVersion: minVersion,
      storeUrl: storeUrl,
      update: update,
    );
  }
}
