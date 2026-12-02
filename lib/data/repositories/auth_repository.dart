import '../models/profile.dart';

/// Which sign-in portal is used (R1.2).
enum Portal { user, admin }

/// Accounts and sign-in for all three roles (spec 4). One implementation
/// talks to Supabase Auth, the other works on demo data.
abstract class AuthRepository {
  /// True while a session exists on this phone.
  bool get hasSession;

  /// Email of the current session (also before the profile exists).
  String? get sessionEmail;

  /// Fires when the session ends outside the app's control
  /// (refresh failed, signed out on another device with "all devices").
  Stream<void> get sessionEnded;

  /// `null` when signed in but the profile is not completed yet (spec 4.3).
  Future<Profile?> fetchMyProfile();

  // ── Registration (spec 4.3) ──────────────────────────────────────────
  Future<void> sendSignUpCode(String email);
  Future<void> verifySignUpCode(String email, String code);
  Future<Profile> completeRegistration(RegistrationInput input, String password);

  // ── Sign-in (spec 4.4) ────────────────────────────────────────────────
  Future<Profile?> signIn(String email, String password);

  // ── Forgot password (spec 4.6) ───────────────────────────────────────
  Future<void> sendPasswordResetCode(String email);
  Future<void> verifyPasswordResetCode(String email, String code);
  Future<void> setNewPassword(String password);

  // ── Account ──────────────────────────────────────────────────────────
  Future<void> changePassword(String currentPassword, String newPassword);
  /// Staff only (CR-12.5.3).
  Future<Profile> updateMobile(String mobile);

  /// Users only (CR-12.5.2); staff names are changed by a Super Admin.
  Future<Profile> updateName(String name);
  Future<Profile> acceptTerms();
  Future<void> signOut({bool everywhere = false});
  Future<void> deleteAccount();
}
