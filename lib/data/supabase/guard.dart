import 'dart:async';

import '../../core/errors/app_exception.dart';

/// Runs a backend call and converts every failure into an [AppException]
/// with a message written for users (spec 8.3).
Future<T> guard<T>(Future<T> Function() body, {Duration timeout = const Duration(seconds: 25)}) async {
  try {
    return await body().timeout(timeout);
  } catch (e) {
    throw AppException.from(e);
  }
}

/// Reads are retried up to 3 times (after 1 s, 2 s, 4 s) on network errors
/// or timeouts. Writes are never retried automatically (spec 8.3).
Future<T> guardRead<T>(Future<T> Function() body) async {
  const delays = [Duration(seconds: 1), Duration(seconds: 2), Duration(seconds: 4)];
  for (var attempt = 0;; attempt++) {
    try {
      return await guard(body, timeout: const Duration(seconds: 15));
    } on AppException catch (e) {
      final retryable = e.offline || (e.code != null && e.code!.startsWith('5'));
      if (!retryable || attempt >= delays.length) rethrow;
      await Future<void>.delayed(delays[attempt]);
    }
  }
}
