import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/profile.dart';

/// Offline fallback (spec 8.4): the last successful data is kept on the
/// phone as JSON and shown immediately on the next start or when offline.
/// Separate keys per data mode, so demo data never mixes with live data.
class LocalCache {
  LocalCache(this._prefs, this._mode);

  final SharedPreferences _prefs;
  final String _mode;

  static const _prefix = 'cache.';
  String _k(String name) => '$_prefix$_mode.$name';

  Future<void> writeJson(String name, Object? value) =>
      _prefs.setString(_k(name), jsonEncode({'at': DateTime.now().toUtc().toIso8601String(), 'v': value}));

  Future<void> remove(String name) => _prefs.remove(_k(name));

  /// Returns the stored value, or null.
  dynamic readJson(String name) {
    final raw = _prefs.getString(_k(name));
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map)['v'];
    } catch (_) {
      return null;
    }
  }

  DateTime? savedAt(String name) {
    final raw = _prefs.getString(_k(name));
    if (raw == null) return null;
    try {
      return DateTime.parse((jsonDecode(raw) as Map)['at'] as String);
    } catch (_) {
      return null;
    }
  }

  Future<void> writeProfile(Profile p) => writeJson('profile', p.toJson());

  Profile? readProfile() {
    final v = readJson('profile');
    if (v is! Map) return null;
    try {
      return Profile.fromJson(Map<String, dynamic>.from(v));
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    for (final key in _prefs.getKeys().where((k) => k.startsWith('$_prefix$_mode.')).toList()) {
      await _prefs.remove(key);
    }
  }
}
