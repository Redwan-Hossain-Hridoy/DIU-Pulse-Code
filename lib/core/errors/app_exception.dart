import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// CR-09.2.4 – the event itself was saved, but some new photos did not
/// upload. The form stays open, marks those photos with Retry, and a second
/// save uploads them again without creating another event.
class PhotoUploadFailure extends AppException {
  const PhotoUploadFailure(super.message, {required this.eventId, required this.failedPaths});

  final String eventId;

  /// Local paths of the photos that are not stored yet.
  final List<String> failedPaths;
}

/// One error type for every screen: [message] is always written for users.
class AppException implements Exception {
  const AppException(this.message, {this.code, this.offline = false});

  final String message;
  final String? code;
  final bool offline;

  static const offlineMessage = 'You are offline — try again when connected.';

  /// Converts anything thrown by Supabase, the network or our own code into
  /// a readable [AppException] (spec 8.3).
  static AppException from(Object error) {
    if (error is AppException) return error;
    if (error is SocketException || error is TimeoutException || error is HttpException) {
      return const AppException(offlineMessage, offline: true);
    }
    if (error is AuthException) return _auth(error);
    if (error is PostgrestException) return _postgrest(error);
    if (error is StorageException) {
      return AppException('Photo upload failed: ${error.message}', code: error.statusCode);
    }
    if (error is FunctionException) {
      final details = error.details;
      if (details is Map && details['error'] is String) {
        return AppException(details['error'] as String, code: '${error.status}');
      }
      return AppException('The server could not complete this request (${error.status}).');
    }
    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('Failed host lookup') ||
        text.contains('ClientException')) {
      return const AppException(offlineMessage, offline: true);
    }
    return AppException('Something went wrong. Please try again.\n($text)');
  }

  static AppException _auth(AuthException e) {
    final m = e.message.toLowerCase();
    final code = e.code ?? '';
    if (code == 'invalid_credentials' || m.contains('invalid login credentials')) {
      return const AppException('Incorrect email or password.', code: 'invalid_credentials');
    }
    if (code == 'otp_expired' || m.contains('expired') || m.contains('invalid otp') ||
        m.contains('token has expired or is invalid')) {
      return const AppException('This code is wrong or has expired.', code: 'otp_invalid');
    }
    if (code == 'over_email_send_rate_limit' || m.contains('rate limit') ||
        m.contains('only request this after')) {
      return const AppException(
        'Please wait a minute before asking for another code.',
        code: 'rate_limited',
      );
    }
    if (code == 'weak_password' || m.contains('password should')) {
      return const AppException(
        'Password must be at least 8 characters and contain letters and digits.',
        code: 'weak_password',
      );
    }
    if (code == 'same_password') {
      return const AppException('The new password must be different from the old one.');
    }
    if (m.contains('official diu email') || code == 'hook_reject') {
      return const AppException('Please use your official DIU email address.');
    }
    if (code == 'email_not_confirmed') {
      return const AppException('Please verify your email first.');
    }
    if (code == 'user_banned') {
      return const AppException('This account is suspended. Contact support.');
    }
    if (code == 'signup_disabled' || code == 'otp_disabled') {
      return const AppException('No account exists for this email. Please register first.');
    }
    return AppException(e.message, code: code);
  }

  static AppException _postgrest(PostgrestException e) {
    // Our database functions raise messages written for users with
    // SQLSTATE P0001 (raise exception) or custom codes starting with 'DP'.
    if (e.code == 'P0001' || (e.code ?? '').startsWith('DP')) {
      return AppException(e.message, code: e.code);
    }
    if (e.code == '23505') {
      return AppException(_uniqueMessage(e.message), code: e.code);
    }
    if (e.code == '42501' || e.code == 'PGRST301') {
      return const AppException('You do not have permission to do this.', code: '42501');
    }
    if (e.code == '23514') {
      return const AppException('Some details are not in the allowed format.', code: '23514');
    }
    if (e.code == 'PGRST116') {
      return const AppException('This item is no longer available.', code: 'not_found');
    }
    return AppException(e.message, code: e.code);
  }

  static String _uniqueMessage(String raw) {
    if (raw.contains('id_number')) return 'This ID is already registered to another account.';
    if (raw.contains('email')) return 'This email is already registered.';
    if (raw.contains('name')) return 'That name already exists.';
    return 'This already exists.';
  }

  @override
  String toString() => message;
}
