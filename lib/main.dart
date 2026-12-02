import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/services/bootstrap.dart';
import 'core/services/crash_report.dart';
import 'core/widgets/friendly_error.dart';
import 'core/services/push_service.dart';
import 'state/app_state.dart';
import 'state/notifications_state.dart';

/// Start-up order (spec 15.1):
///  1. Flutter binding
///  2. Firebase + background message handler (spec 9.4)
///  3. Supabase with encrypted session storage      → inside [bootProvider]
///  4. Notification channels                        → inside [bootProvider]
///  5. Offline cache + minimum-version check        → inside [bootProvider]
///  6. runApp – the auth state decides which shell is shown.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // CR-22.5.3: release builds never show Flutter's red/grey error screen.
  if (kReleaseMode) {
    FriendlyError.install(navigatorKey);
    FlutterError.onError = (d) => CrashReport.record(d.exception, d.stack, reason: d.context?.toString());
    // CR-27.4 – errors outside Flutter's frames (async code) too.
    PlatformDispatcher.instance.onError = (error, stack) {
      CrashReport.record(error, stack, fatal: true);
      return true;
    };
  }
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final prefs = await SharedPreferences.getInstance();

  // R1.3 – use Android's system photo picker (no media permission needed).
  final picker = ImagePickerPlatform.instance;
  if (picker is ImagePickerAndroid) picker.useAndroidPhotoPicker = true;

  // Touch haptics switch (spec 10) before the first screen.
  HapticsSetting.load(prefs);
  registerNotificationHooks();

  if (DataModeStore.read(prefs) == DataMode.live) {
    final firebaseError = await Bootstrap.ensureFirebase();
    if (firebaseError == null) FirebaseMessaging.onBackgroundMessage(firebaseBackgroundHandler);
    // Step 4: notification channels, message listeners, a tapped notification.
    if (!Bootstrap.startupSteps.contains(PushService.start)) Bootstrap.startupSteps.add(PushService.start);
  }

  runApp(
    AppRestarter(
      prefs: prefs,
      builder: (mode) => ProviderScope(
        // Network calls are retried by our own code (spec 8.3), not by Riverpod.
        retry: (_, _) => null,
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          dataModeProvider.overrideWithValue(mode),
        ],
        child: const DiuPulseApp(),
      ),
    ),
  );
}
