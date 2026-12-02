// Firebase settings for the Android app, copied from
// android/app/google-services.json (Firebase project diu-pulse-5a9c5).
// These values identify the app; they are not secrets (spec 3.3), but keep
// them in the private code repository only.
//
// If you ever re-register the app, regenerate this file with
// `flutterfire configure` or copy the new values from google-services.json.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  static FirebaseOptions get currentPlatform {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError('DIU Pulse is configured for Android only.');
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAgHigp26uXD80f9msbMWJWK1h-pmF7F5Y',
    appId: '1:351439687889:android:f2ee81f22bcaf78b8975f0',
    messagingSenderId: '351439687889',
    projectId: 'diu-pulse-5a9c5',
    storageBucket: 'diu-pulse-5a9c5.firebasestorage.app',
  );
}
