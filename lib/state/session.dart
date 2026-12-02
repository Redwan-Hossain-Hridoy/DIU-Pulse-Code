import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../data/models/profile.dart';
import '../data/repositories/auth_repository.dart';
import 'providers.dart';
import 'session_hooks.dart';

/// What the root of the app should show.
sealed class Session {
  const Session();
}

class SignedOut extends Session {
  const SignedOut({this.message});

  /// Shown once on the portal screen (e.g. "Your session ended").
  final String? message;
}

/// Email verified but "Complete your profile" not finished (spec 4.3).
class NeedsProfile extends Session {
  const NeedsProfile(this.email);
  final String email;
}

/// A newer Terms/Privacy version must be accepted (spec 4.4 step 5, R2.9).
class NeedsTerms extends Session {
  const NeedsTerms(this.profile);
  final Profile profile;
}

class Ready extends Session {
  const Ready(this.profile);
  final Profile profile;
}

final sessionProvider = AsyncNotifierProvider<SessionController, Session>(SessionController.new);

/// The signed-in profile, or null.
final currentProfileProvider = Provider<Profile?>((ref) {
  final s = ref.watch(sessionProvider).value;
  return switch (s) {
    Ready(:final profile) => profile,
    NeedsTerms(:final profile) => profile,
    _ => null,
  };
});

/// All sign-in, registration and sign-out steps go through this controller,
/// so the root screen changes only once a step has fully succeeded.
class SessionController extends AsyncNotifier<Session> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);
  StreamSubscription<void>? _endedSub;

  @override
  Future<Session> build() async {
    final repo = ref.watch(authRepositoryProvider);
    _endedSub?.cancel();
    _endedSub = repo.sessionEnded.listen((_) {
      if (state.value is! SignedOut) {
        state = const AsyncData(SignedOut(message: 'Your session has ended. Please sign in again.'));
      }
    });
    ref.onDispose(() => _endedSub?.cancel());

    if (!repo.hasSession) return const SignedOut();
    try {
      final profile = await repo.fetchMyProfile();
      return _resolve(profile, repo.sessionEmail);
    } on AppException catch (e) {
      if (e.offline) {
        // Offline start: open with the last known profile (spec 8.4).
        final cached = await ref.read(sessionHooksProvider).cachedProfile();
        if (cached != null) return Ready(cached);
      }
      return SignedOut(message: e.offline ? null : e.message);
    }
  }

  Future<Session> _resolve(Profile? p, String? email) async {
    if (p == null) return NeedsProfile(email ?? '');
    if (p.suspended) {
      await _repo.signOut();
      return const SignedOut(message: 'This account is suspended. Contact support.');
    }
    await ref.read(sessionHooksProvider).onProfileLoaded(p);
    if (p.needsTerms) return NeedsTerms(p);
    return Ready(p);
  }

  /// Spec 4.4 – sign in through a portal; refuses the wrong portal.
  Future<void> signIn(String email, String password, Portal portal) async {
    final profile = await _repo.signIn(email.trim().toLowerCase(), password);
    if (profile == null) {
      if (portal == Portal.admin) {
        await _repo.signOut();
        throw const AppException('No Admin account exists for this email.');
      }
      state = AsyncData(NeedsProfile(email));
      return;
    }
    if (profile.suspended) {
      await _repo.signOut();
      throw const AppException('This account is suspended. Contact support.');
    }
    if (portal == Portal.user && profile.role.isStaff) {
      await _repo.signOut();
      throw const AppException('This account signs in through the Admin Portal.');
    }
    if (portal == Portal.admin && !profile.role.isStaff) {
      await _repo.signOut();
      // CR-14.4.3
      throw const AppException("This account isn't an Admin. Use the User Portal.");
    }
    state = AsyncData(await _resolve(profile, email));
  }

  Future<void> sendSignUpCode(String email) => _repo.sendSignUpCode(email.trim().toLowerCase());

  /// After the code is verified the person either continues to
  /// "Complete your profile" or — if the email already had an account —
  /// is signed in directly. Returns a message for that second case.
  Future<String?> verifySignUpCode(String email, String code) async {
    await _repo.verifySignUpCode(email.trim().toLowerCase(), code.trim());
    final profile = await _repo.fetchMyProfile();
    if (profile != null && profile.role.isStaff) {
      await _repo.signOut();
      throw const AppException('This account signs in through the Admin Portal.');
    }
    state = AsyncData(await _resolve(profile, email));
    return profile == null ? null : 'You already have an account, so you are now signed in.';
  }

  Future<void> completeRegistration(RegistrationInput input, String password) async {
    final profile = await _repo.completeRegistration(input, password);
    state = AsyncData(await _resolve(profile, profile.email));
  }

  Future<void> acceptTerms() async {
    final profile = await _repo.acceptTerms();
    state = AsyncData(await _resolve(profile, profile.email));
  }

  Future<void> updateMobile(String mobile) async {
    final profile = await _repo.updateMobile(mobile);
    state = AsyncData(await _resolve(profile, profile.email));
  }

  /// CR-12.5.2 – a User changes their own name.
  Future<void> updateName(String name) async {
    final profile = await _repo.updateName(name);
    state = AsyncData(await _resolve(profile, profile.email));
  }

  /// Reloads the profile (e.g. after a role change by a Super Admin).
  Future<void> refreshProfile() async {
    try {
      final profile = await _repo.fetchMyProfile();
      final next = await _resolve(profile, _repo.sessionEmail);
      // A role change while signed in: start fresh in the right shell.
      state = AsyncData(next);
    } on AppException {
      // keep the current state when offline
    }
  }

  /// Spec 4.5 – removes this phone's push token, then signs out.
  Future<void> signOut({bool everywhere = false, String? message}) async {
    await ref.read(sessionHooksProvider).beforeSignOut();
    await _repo.signOut(everywhere: everywhere);
    await ref.read(sessionHooksProvider).afterSignOut();
    state = AsyncData(SignedOut(message: message));
  }

  /// Spec 4.10 – deletes the account and everything personal.
  Future<void> deleteAccount() async {
    final hooks = ref.read(sessionHooksProvider);
    await hooks.beforeSignOut();
    try {
      await _repo.deleteAccount();
    } catch (_) {
      // Not deleted (offline, Original Super Admin…): put this phone's push
      // registration back and stay signed in.
      final p = ref.read(currentProfileProvider);
      if (p != null) await hooks.onProfileLoaded(p);
      rethrow;
    }
    await hooks.afterSignOut();
    state = const AsyncData(SignedOut(message: 'Your account has been deleted.'));
  }

  /// Used by the "Complete your profile" screen's "Use another email".
  Future<void> abandonRegistration() => signOut();
}
