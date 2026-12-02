import '../config/app_constants.dart';

/// Form validators. Messages are short and tell the person how to fix it.
class Validators {
  Validators._();

  static final RegExp _email = RegExp(r'^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$');
  static final RegExp _mobile = RegExp(r'^01[0-9]{9}$');
  static final RegExp _studentId = RegExp(r'^[0-9]+(-[0-9]+)*$');
  static final RegExp _employeeId = RegExp(r'^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$');

  static String normalizeEmail(String v) => v.trim().toLowerCase();

  static String domainOf(String email) {
    final at = email.lastIndexOf('@');
    return at < 0 ? '' : email.substring(at + 1).toLowerCase();
  }

  static bool isDiuEmail(String email) =>
      AppRules.allowedEmailDomains.contains(domainOf(normalizeEmail(email)));

  /// R2.1 – official DIU email, for registration and admin creation.
  static String? diuEmail(String? value) {
    final v = normalizeEmail(value ?? '');
    if (v.isEmpty) return 'Email is required';
    if (!_email.hasMatch(v)) return 'Enter a valid email address';
    if (!isDiuEmail(v)) {
      return 'Use an official DIU email (@diu.edu.bd, @s.diu.edu.bd, '
          '@daffodilvarsity.edu.bd or @hrdi.ac)';
    }
    return null;
  }

  /// Sign-in. The Admin Portal accepts any address because the Original
  /// Super Admin keeps a personal email (R2.1); the server decides.
  static String? signInEmail(String? value, {required bool adminPortal}) {
    final v = normalizeEmail(value ?? '');
    if (v.isEmpty) return 'Email is required';
    if (!_email.hasMatch(v)) return 'Enter a valid email address';
    if (adminPortal) return null;
    return diuEmail(v);
  }

  static String? mobile(String? value) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return 'Mobile number is required';
    if (!_mobile.hasMatch(v)) return 'Enter 11 digits starting with 01 (e.g. 01712345678)';
    return null;
  }

  /// Staff names (entered by a Super Admin): 3–80 characters.
  static String? fullName(String? value) {
    final v = (value ?? '').trim();
    if (v.length < AppRules.nameMin) return 'Enter the full name (at least 3 characters)';
    if (v.length > AppRules.nameMax) return 'Name is too long (max 80 characters)';
    return null;
  }

  static final RegExp _nameChars = RegExp(r"^[\p{L}\p{M} .'’\-]+$", unicode: true);
  static final RegExp _hasLetter = RegExp(r'\p{L}', unicode: true);

  /// Trims and collapses spaces, as the database does.
  static String cleanName(String v) => v.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// CR-12.1.1 – a User's name: 3–60 characters; letters (any script),
  /// spaces, dots, hyphens and apostrophes (same rule as the database).
  static String? personName(String? value) {
    final v = cleanName(value ?? '');
    if (v.isEmpty) return 'Name is required';
    if (v.runes.length < AppRules.userNameMin || v.runes.length > AppRules.userNameMax) {
      return 'Use 3–60 characters';
    }
    if (!_nameChars.hasMatch(v) || !_hasLetter.hasMatch(v)) {
      return 'Use only letters, spaces, dots, hyphens and apostrophes';
    }
    return null;
  }

  /// R2.5 – digits and single hyphens, 4–20 characters; employees may use letters.
  static String? idNumber(String? value, {bool employee = false}) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return employee ? 'Employee ID is required' : 'Student ID is required';
    if (v.length < 4 || v.length > 20) return 'ID must be 4–20 characters';
    final ok = employee ? _employeeId.hasMatch(v) : _studentId.hasMatch(v);
    if (!ok) {
      return employee
          ? 'Use letters, digits and single hyphens (not at the start or end)'
          : 'Use digits and single hyphens only (e.g. 242-35-042)';
    }
    return null;
  }

  static String? requiredText(String? value, String field, {int min = 2, int max = 120}) {
    final v = (value ?? '').trim();
    if (v.isEmpty) return '$field is required';
    if (v.length < min) return '$field must be at least $min characters';
    if (v.length > max) return '$field must be at most $max characters';
    return null;
  }

  /// B2.8 – at least 8 characters with letters and digits; uppercase,
  /// lowercase and special characters are allowed.
  static String? password(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Password is required';
    if (v.length < AppRules.passwordMinLength) return 'Use at least 8 characters';
    if (!RegExp(r'[A-Za-z]').hasMatch(v) || !RegExp(r'[0-9]').hasMatch(v)) {
      return 'Use at least one letter and one digit (symbols like !@#\$% are allowed)';
    }
    if (v.contains(' ')) return 'Spaces are not allowed';
    return null;
  }

  static String? confirmPassword(String? value, String original) {
    if ((value ?? '').isEmpty) return 'Please confirm the password';
    if (value != original) return 'Passwords do not match';
    return null;
  }

  static String? otp(String? value) {
    final v = (value ?? '').trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(v)) return 'Enter the 6-digit code';
    return null;
  }
}
