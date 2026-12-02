import 'dart:async';

import '../../core/errors/app_exception.dart';
import '../../core/utils/validators.dart';
import '../models/profile.dart';
import '../repositories/auth_repository.dart';
import 'demo_store.dart';

/// Demo accounts work offline. Every code is 123456; passwords are demo1234.
class DemoAuthRepository implements AuthRepository {
  DemoAuthRepository(this._s);

  final DemoStore _s;
  final _ended = StreamController<void>.broadcast();
  String? _recoveryEmail;

  @override
  bool get hasSession => _s.currentEmail != null || _s.pendingEmail != null;

  @override
  String? get sessionEmail => _s.currentEmail ?? _s.pendingEmail;

  @override
  Stream<void> get sessionEnded => _ended.stream;

  @override
  Future<Profile?> fetchMyProfile() async {
    await _s.latency(200);
    return _s.currentProfile;
  }

  @override
  Future<void> sendSignUpCode(String email) async {
    await _s.latency();
    if (!Validators.isDiuEmail(email)) {
      throw const AppException('Please use your official DIU email address.');
    }
  }

  @override
  Future<void> verifySignUpCode(String email, String code) async {
    await _s.latency();
    if (code != DemoStore.demoCode) {
      throw const AppException('This code is wrong or has expired.', code: 'otp_invalid');
    }
    final e = Validators.normalizeEmail(email);
    if (_s.accounts.containsKey(e)) {
      _s.currentEmail = e;
    } else {
      _s.pendingEmail = e;
    }
  }

  @override
  Future<Profile> completeRegistration(RegistrationInput i, String password) async {
    await _s.latency();
    final email = _s.pendingEmail;
    if (email == null) throw const AppException('Please verify your email again.');
    final nameError = Validators.personName(i.fullName);
    if (nameError != null) throw AppException(nameError);
    // CR-12.1: a User account has only a name and an email.
    final profile = Profile(
      id: _s.newId('u'),
      role: UserRole.user,
      fullName: Validators.cleanName(i.fullName),
      email: email,
      createdAt: DateTime.now().toUtc(),
      termsAccepted: '1.0',
      privacyAccepted: '1.0',
    );
    _s.accounts[email] = DemoAccount(profile, password);
    _s.pendingEmail = null;
    _s.currentEmail = email;
    return profile;
  }

  @override
  Future<Profile?> signIn(String email, String password) async {
    await _s.latency();
    final acc = _s.accounts[Validators.normalizeEmail(email)];
    if (acc == null || acc.password != password) {
      throw const AppException('Incorrect email or password.', code: 'invalid_credentials');
    }
    _s.currentEmail = acc.profile.email;
    return acc.profile;
  }

  @override
  Future<void> sendPasswordResetCode(String email) async {
    await _s.latency();
    _recoveryEmail = Validators.normalizeEmail(email);
  }

  @override
  Future<void> verifyPasswordResetCode(String email, String code) async {
    await _s.latency();
    if (code != DemoStore.demoCode) {
      throw const AppException('This code is wrong or has expired.', code: 'otp_invalid');
    }
    _recoveryEmail = Validators.normalizeEmail(email);
  }

  @override
  Future<void> setNewPassword(String password) async {
    await _s.latency();
    final acc = _s.accounts[_recoveryEmail ?? _s.currentEmail];
    acc?.password = password;
  }

  @override
  Future<void> changePassword(String currentPassword, String newPassword) async {
    await _s.latency();
    final acc = _s.accounts[_s.currentEmail];
    if (acc == null) throw const AppException('Please sign in again.');
    if (acc.password != currentPassword) {
      throw const AppException('Your current password is not correct.');
    }
    acc.password = newPassword;
  }

  @override
  Future<Profile> updateMobile(String mobile) async {
    await _s.latency();
    final acc = _s.accounts[_s.currentEmail]!;
    if (!acc.profile.isStaff) throw const AppException('DIU Pulse does not keep a mobile number for User accounts.');
    acc.profile = acc.profile.copyWith(mobile: mobile.trim());
    return acc.profile;
  }

  @override
  Future<Profile> updateName(String name) async {
    await _s.latency();
    final acc = _s.accounts[_s.currentEmail]!;
    if (acc.profile.isStaff) {
      throw const AppException('Admin and Super Admin names are changed by a Super Admin.');
    }
    final error = Validators.personName(name);
    if (error != null) throw AppException(error);
    acc.profile = acc.profile.copyWith(fullName: Validators.cleanName(name));
    _s.notify('profiles');
    return acc.profile;
  }

  @override
  Future<Profile> acceptTerms() async {
    await _s.latency();
    final acc = _s.accounts[_s.currentEmail]!;
    acc.profile = acc.profile.copyWith(
      termsAccepted: acc.profile.termsVersion,
      privacyAccepted: acc.profile.privacyVersion,
    );
    return acc.profile;
  }

  @override
  Future<void> signOut({bool everywhere = false}) async {
    _s.currentEmail = null;
    _s.pendingEmail = null;
  }

  @override
  Future<void> deleteAccount() async {
    await _s.latency();
    final p = _s.currentProfile;
    if (p == null) return;
    if (p.isOriginalSuperAdmin) {
      throw const AppException('Transfer the Original Super Admin status before deleting this account.');
    }
    // R2.12: the account, its Interested marks, deleted alerts, follows and settings.
    for (final map in _s.interests.values) {
      map.remove(p.id);
    }
    for (final n in _s.notices.items) {
      n.dismissedBy.remove(p.id);
    }
    _s.notices.prefs.remove(p.id);
    _s.notices.follows.remove(p.id);
    _s.accounts.remove(p.email);
    _s.currentEmail = null;
    _s.notify('events');
  }
}
