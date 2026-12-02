import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/services/local_cache.dart';
import '../data/models/profile.dart';
import 'app_state.dart';

/// Work that must happen around sign-in and sign-out, kept in one place:
/// offline cache (spec 8.4) and, from Stage 9, push registration (spec 9.7).
class SessionHooks {
  SessionHooks(this.ref);

  final Ref ref;

  LocalCache get _cache => ref.read(localCacheProvider);

  /// Extra steps registered by later features (push service, preferences).
  static final List<Future<void> Function(Ref ref, Profile profile)> profileLoaded = [];
  static final List<Future<void> Function(Ref ref)> signingOut = [];

  Future<Profile?> cachedProfile() async => _cache.readProfile();

  Future<void> onProfileLoaded(Profile p) async {
    await _cache.writeProfile(p);
    for (final hook in profileLoaded) {
      try {
        await hook(ref, p);
      } catch (_) {
        // Never block sign-in because of an optional step.
      }
    }
  }

  Future<void> beforeSignOut() async {
    for (final hook in signingOut) {
      try {
        await hook(ref);
      } catch (_) {}
    }
  }

  /// Spec 8.4 – the cache is cleared on sign-out and account deletion.
  Future<void> afterSignOut() => _cache.clear();
}

final sessionHooksProvider = Provider<SessionHooks>((ref) => SessionHooks(ref));

final localCacheProvider = Provider<LocalCache>(
  (ref) => LocalCache(ref.watch(sharedPrefsProvider), ref.watch(dataModeProvider).name),
);
