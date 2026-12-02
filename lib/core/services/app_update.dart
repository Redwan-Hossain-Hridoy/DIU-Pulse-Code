import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/engagement.dart';
import 'bootstrap.dart';

/// CR-25.1 – which build this is, chosen at build time with
/// `--dart-define=DISTRIBUTION=github` (default) or `=play`. The Play build
/// contains no self-update code (the GitHub branches below are removed by
/// the compiler because [isPlay] is a constant) and no install permission
/// (android/app/build.gradle.kts reads the same define).
class Distribution {
  Distribution._();

  static const name = String.fromEnvironment('DISTRIBUTION', defaultValue: 'github');
  static const isPlay = name == 'play';
  static const playPage = 'https://play.google.com/store/apps/details?id=com.redwanhridoy.diupulse';
  static const githubPage = 'https://github.com/${AppSettingsSpec.releaseRepo}/releases';
}

/// The update settings of App settings (CR-05.5, CR-25.2.3).
class UpdateConfig {
  const UpdateConfig({
    this.latestVersion,
    this.notes = '',
    this.apkUrl,
    this.apkSha256,
    this.playStoreUrl,
    this.minVersion,
  });

  final String? latestVersion;
  final String notes;
  final String? apkUrl;
  final String? apkSha256;
  final String? playStoreUrl;
  final String? minVersion;

  static String? _s(Object? v) {
    final t = v?.toString().trim() ?? '';
    return t.isEmpty ? null : t;
  }

  factory UpdateConfig.fromConfig(Map<String, Object?> m) => UpdateConfig(
        latestVersion: _s(m['latest_app_version']),
        notes: _s(m['latest_app_notes']) ?? '',
        apkUrl: _s(m['apk_url']),
        apkSha256: _s(m['apk_sha256'])?.toLowerCase(),
        playStoreUrl: _s(m['play_store_url']),
        minVersion: _s(m['min_app_version']),
      );

  static const keys = ['latest_app_version', 'latest_app_notes', 'apk_url', 'apk_sha256', 'play_store_url', 'min_app_version'];

  /// The first line of the notes is the reason shown on "Update required".
  String get reason => notes.split('\n').first.trim();

  List<String> get noteLines => [for (final l in notes.split('\n')) if (l.trim().isNotEmpty) l.trim()].take(5).toList();

  /// CR-25.5.2 – only release downloads of the configured repository.
  bool get apkLinkOk => apkUrl != null && AppSettingsSpec.apkUrlOk(apkUrl!);

  bool get hashOk => apkSha256 != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(apkSha256!);

  /// CR-25.1.3 – the Play release exists: the GitHub build tells people to
  /// move (setting filled and the notes mention Google Play).
  bool get playReleaseExists => playStoreUrl != null && notes.toLowerCase().contains('google play');
}

/// CR-25.3 – when the "Update available" sheet is shown.
class UpdateNotice {
  UpdateNotice._();

  static const _lastCheck = 'update.lastCheck';
  static const _later = 'update.later';

  /// At start, at most once every 24 hours (CR-25.3.1).
  static bool checkDue(SharedPreferences prefs, DateTime now) {
    final last = DateTime.tryParse(prefs.getString(_lastCheck) ?? '');
    return last == null || now.difference(last) >= const Duration(hours: 24);
  }

  static Future<void> markChecked(SharedPreferences prefs, DateTime now) =>
      prefs.setString(_lastCheck, now.toUtc().toIso8601String());

  /// The version to offer, or null. "Later" hides the notice for 3 days or
  /// until an even newer version is published (CR-25.3.3).
  static String? offer(UpdateConfig c, String installed, SharedPreferences prefs, DateTime now) {
    final latest = c.latestVersion;
    if (latest == null || Bootstrap.compareVersions(installed, latest) >= 0) return null;
    final later = (prefs.getString(_later) ?? '').split('|');
    if (later.length == 2 && later[0] == latest) {
      final until = DateTime.tryParse(later[1]);
      if (until != null && now.isBefore(until)) return null;
    }
    return latest;
  }

  static Future<void> later(SharedPreferences prefs, String version, DateTime now) =>
      prefs.setString(_later, '$version|${now.toUtc().add(const Duration(days: 3)).toIso8601String()}');
}

class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.message);

  final String message;

  static const damaged = 'The download is damaged. Please try again.';

  @override
  String toString() => message;
}

/// CR-25.5 – the GitHub build downloads the APK into the app's private
/// storage with progress and Cancel, checks its SHA-256 and hands it to
/// Android's installer (the person confirms there; nothing installs silently).
class ApkUpdater {
  ApkUpdater._();

  static const _channel = MethodChannel('diu_pulse/update');

  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/updates');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// CR-25.5.7 – old downloads go after installation or after 24 hours.
  static Future<void> cleanUp({required String installed}) async {
    if (Distribution.isPlay) return;
    try {
      final d = await _dir();
      await for (final f in d.list()) {
        if (f is! File) continue;
        final age = DateTime.now().difference(await f.lastModified());
        final v = RegExp(r'diu-pulse-(\d+\.\d+\.\d+)\.apk$').firstMatch(f.path)?.group(1);
        if (age > const Duration(hours: 24) || v == null || Bootstrap.compareVersions(v, installed) <= 0) {
          await f.delete();
        }
      }
    } catch (_) {}
  }

  /// Downloads [c.apkUrl]; [onProgress] gets 0–1 (null when the size is
  /// unknown). Completing [cancel] stops the download and deletes the file.
  static Future<File> download(
    UpdateConfig c, {
    required void Function(double? progress) onProgress,
    required Future<void> cancel,
    HttpClient? client,
  }) async {
    if (Distribution.isPlay) throw const UpdateDownloadException('This build updates through Google Play.');
    if (!c.apkLinkOk) {
      throw const UpdateDownloadException('The update link is not a DIU Pulse release on GitHub. Ask a Super Admin.');
    }
    if (!c.hashOk) throw const UpdateDownloadException('The update has no valid SHA-256 hash. Ask a Super Admin.');
    final http = client ?? HttpClient();
    var cancelled = false;
    final file = File('${(await _dir()).path}/diu-pulse-${c.latestVersion}.apk');
    IOSink? sink;
    unawaited(cancel.then((_) {
      cancelled = true;
      http.close(force: true);
    }));
    try {
      final req = await http.getUrl(Uri.parse(c.apkUrl!));
      req.followRedirects = true;
      req.maxRedirects = 5;
      final res = await req.close();
      if (res.statusCode != 200) throw UpdateDownloadException('The download failed (${res.statusCode}). Please try again.');
      final total = res.contentLength;
      var got = 0;
      sink = file.openWrite();
      final hash = AccumulatorSink<Digest>();
      final hasher = sha256.startChunkedConversion(hash);
      await for (final chunk in res) {
        if (cancelled) break;
        sink.add(chunk);
        hasher.add(chunk);
        got += chunk.length;
        onProgress(total > 0 ? got / total : null);
      }
      await sink.close();
      sink = null;
      hasher.close();
      if (cancelled) throw const UpdateDownloadException('Download cancelled.');
      // CR-25.5.3 – the file must have the hash from App settings.
      if (hash.events.single.toString() != c.apkSha256) {
        await file.delete();
        throw const UpdateDownloadException(UpdateDownloadException.damaged);
      }
      return file;
    } on UpdateDownloadException {
      await sink?.close();
      if (await file.exists() && cancelled) await file.delete();
      rethrow;
    } catch (_) {
      await sink?.close();
      if (await file.exists()) await file.delete();
      if (cancelled) throw const UpdateDownloadException('Download cancelled.');
      throw const UpdateDownloadException('The download stopped. Check the internet connection and try again.');
    } finally {
      if (client == null) http.close();
    }
  }

  /// Android 8+: has the person allowed DIU Pulse to install updates?
  static Future<bool> canInstall() async {
    try {
      return await _channel.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openInstallSettings() async {
    try {
      await _channel.invokeMethod<void>('openInstallSettings');
    } catch (_) {}
  }

  /// Opens Android's installer for [file]; false when it could not open.
  static Future<bool> install(File file) async {
    try {
      return await _channel.invokeMethod<bool>('installApk', {'path': file.path}) ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// CR-25.7 – the Play build: Google Play's in-app update (flexible for
/// "Update available", immediate for "Update required").
class PlayUpdater {
  PlayUpdater._();

  static const _channel = MethodChannel('diu_pulse/update');

  /// True when Play's update screen opened; false: open the Play page.
  static Future<bool> start({required bool immediate}) async {
    try {
      return await _channel.invokeMethod<bool>('playUpdate', {'immediate': immediate}) ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// Collects the single digest of a chunked hash.
class AccumulatorSink<T> implements Sink<T> {
  final events = <T>[];

  @override
  void add(T event) => events.add(event);

  @override
  void close() {}
}
