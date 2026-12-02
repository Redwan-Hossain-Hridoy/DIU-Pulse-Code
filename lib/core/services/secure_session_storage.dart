import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps the Supabase session (including the refresh token) in Android's
/// encrypted storage instead of plain preferences (spec 14.3).
class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage();

  static const _key = 'diu_pulse_supabase_session';
  static const _storage = FlutterSecureStorage();

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async {
    try {
      return await _storage.containsKey(key: _key);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> accessToken() async {
    try {
      return await _storage.read(key: _key);
    } catch (_) {
      // Keystore problems (e.g. after a backup restore) – start signed out.
      return null;
    }
  }

  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _key, value: persistSessionString);

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _key);
}

/// PKCE verifier storage (used by password-reset flows) – also encrypted.
class SecureAsyncStorage extends GotrueAsyncStorage {
  const SecureAsyncStorage();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> getItem({required String key}) => _storage.read(key: key);

  @override
  Future<void> removeItem({required String key}) => _storage.delete(key: key);

  @override
  Future<void> setItem({required String key, required String value}) =>
      _storage.write(key: key, value: value);
}
