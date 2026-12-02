import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../models/profile.dart';
import '../repositories/auth_repository.dart';
import 'guard.dart';

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._db);

  final SupabaseClient _db;
  GoTrueClient get _auth => _db.auth;

  @override
  bool get hasSession => _auth.currentSession != null;

  @override
  String? get sessionEmail => _auth.currentUser?.email;

  @override
  Stream<void> get sessionEnded =>
      _auth.onAuthStateChange.where((s) => s.event == AuthChangeEvent.signedOut).map((_) {});

  @override
  Future<Profile?> fetchMyProfile() => guard(() async {
        final res = await _db.rpc('my_profile');
        if (res == null) return null;
        return Profile.fromJson(Map<String, dynamic>.from(res as Map));
      });

  @override
  Future<void> sendSignUpCode(String email) => guard(() async {
        await _auth.signInWithOtp(email: email, shouldCreateUser: true);
      });

  @override
  Future<void> verifySignUpCode(String email, String code) => guard(() async {
        await _auth.verifyOTP(type: OtpType.email, email: email, token: code);
      });

  @override
  Future<Profile> completeRegistration(RegistrationInput i, String password) => guard(() async {
        // Password first: if the profile step fails, the person can simply
        // correct the name and try again. CR-12.1: name and password only.
        await _auth.updateUser(UserAttributes(password: password));
        final res = await _db.rpc('complete_registration', params: {'p_full_name': i.fullName.trim()});
        return Profile.fromJson(Map<String, dynamic>.from(res as Map));
      });

  @override
  Future<Profile?> signIn(String email, String password) => guard(() async {
        await _auth.signInWithPassword(email: email, password: password);
        return fetchMyProfile();
      });

  @override
  Future<void> sendPasswordResetCode(String email) => guard(() async {
        try {
          await _auth.resetPasswordForEmail(email);
        } on AuthException catch (e) {
          // Spec 4.6: never reveal whether an account exists.
          final m = e.message.toLowerCase();
          if (m.contains('not found') || m.contains('no user')) return;
          rethrow;
        }
      });

  @override
  Future<void> verifyPasswordResetCode(String email, String code) => guard(() async {
        await _auth.verifyOTP(type: OtpType.recovery, email: email, token: code);
      });

  @override
  Future<void> setNewPassword(String password) => guard(() async {
        await _auth.updateUser(UserAttributes(password: password));
        await _signOutOtherPhones();
      });

  /// CR-27.5.6 – after a password change the person's other phones are
  /// signed out (their sessions are revoked; this phone stays signed in).
  Future<void> _signOutOtherPhones() async {
    try {
      await _auth.signOut(scope: SignOutScope.others);
    } catch (_) {
      // The password is changed either way; other sessions also end when
      // their refresh token is next used after the password change.
    }
  }

  @override
  Future<void> changePassword(String currentPassword, String newPassword) => guard(() async {
        final email = _auth.currentUser?.email;
        if (email == null) throw const AppException('Please sign in again.');
        try {
          await _auth.signInWithPassword(email: email, password: currentPassword);
        } on AuthException {
          throw const AppException('Your current password is not correct.');
        }
        await _auth.updateUser(UserAttributes(password: newPassword));
        await _signOutOtherPhones();
      });

  @override
  Future<Profile> updateMobile(String mobile) => guard(() async {
        final res = await _db.rpc('update_my_mobile', params: {'p_mobile': mobile.trim()});
        return Profile.fromJson(Map<String, dynamic>.from(res as Map));
      });

  @override
  Future<Profile> updateName(String name) => guard(() async {
        final res = await _db.rpc('update_my_name', params: {'p_name': name.trim()});
        return Profile.fromJson(Map<String, dynamic>.from(res as Map));
      });

  @override
  Future<Profile> acceptTerms() => guard(() async {
        final res = await _db.rpc('accept_terms');
        return Profile.fromJson(Map<String, dynamic>.from(res as Map));
      });

  @override
  Future<void> signOut({bool everywhere = false}) async {
    try {
      await _auth.signOut(scope: everywhere ? SignOutScope.global : SignOutScope.local);
    } catch (_) {
      // Offline: the local session is removed anyway.
    }
  }

  @override
  Future<void> deleteAccount() => guard(() async {
        await _db.functions.invoke('delete-account', method: HttpMethod.post, body: {'confirm': 'DELETE'});
        // The account no longer exists: drop the local session only.
        try {
          await _auth.signOut(scope: SignOutScope.local);
        } catch (_) {}
      });
}
