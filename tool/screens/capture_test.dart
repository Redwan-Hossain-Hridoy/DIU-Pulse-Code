// Screenshots of the main screens in demo mode, for the UI guide.
// Run:  flutter test tool/screens/capture_test.dart --update-goldens
// The PNGs are written to tool/screens/shots/. Not part of the normal tests.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:diu_pulse/app.dart' show AppRoot;
import 'package:diu_pulse/data/models/profile.dart';
import 'package:diu_pulse/data/demo/demo_store.dart';
import 'package:diu_pulse/features/insights/insights_screen.dart';
import 'package:diu_pulse/features/notifications/notification_settings_screen.dart';
import 'package:diu_pulse/features/organizers/organizer_page_screen.dart';
import 'package:diu_pulse/features/settings/about_screen.dart';
import 'package:diu_pulse/features/settings/help_support_screen.dart';
import 'package:diu_pulse/features/super_admin/activity_log_screen.dart';
import 'package:diu_pulse/features/super_admin/app_settings_screen.dart';
import 'package:diu_pulse/features/super_admin/reports_screen.dart';
import 'package:diu_pulse/features/super_admin/staff_form_screen.dart';
import 'package:diu_pulse/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../test/events_flow_test.dart' show signIn;
import '../../test/helpers.dart';

Future<void> _loadFonts() async {
  final sdk = Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter';
  final dir = '$sdk/bin/cache/artifacts/material_fonts';
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      final bytes = File(f).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await family('Roboto', [
    for (final w in ['Regular', 'Medium', 'Bold', 'Black', 'Light']) '$dir/Roboto-$w.ttf',
  ]);
  await family('MaterialIcons', ['$dir/MaterialIcons-Regular.otf']);
  // Text styles without a font family use the engine default, which is the
  // block font "FlutterTest" in tests; on a phone it is Roboto. Set
  // SCREENS_STRICT=1 to keep the blocks and spot such styles.
  if (Platform.environment['SCREENS_STRICT'] != '1') {
    await family('FlutterTest', [
      for (final w in ['Regular', 'Medium', 'Bold', 'Black', 'Light']) '$dir/Roboto-$w.ttf',
    ]);
  }
  final fonts = Directory('assets/fonts');
  if (fonts.existsSync()) {
    await family('PlusJakartaSans', [
      for (final f in fonts.listSync().whereType<File>().where((f) => f.path.endsWith('.ttf'))) f.path,
    ]);
  }
  final pub = Platform.environment['PUB_CACHE'] ?? '${Platform.environment['HOME']}/.pub-cache';
  final lucide = Directory('$pub/hosted/pub.dev').listSync().whereType<Directory>()
      .where((d) => d.path.contains('lucide_icons_flutter-')).toList();
  if (lucide.isNotEmpty) {
    final font = File('${lucide.last.path}/assets/lucide.ttf');
    if (font.existsSync()) await family('packages/lucide_icons_flutter/Lucide', [font.path]);
  }
}

Future<void> shot(WidgetTester tester, String name) async {
  await tester.pump(const Duration(seconds: 2));
  // Images decode outside the test's fake clock: load them for real.
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate().toList()) {
      if (!e.mounted) continue;
      await precacheImage((e.widget as Image).image, e, onError: (_, _) {});
    }
  });
  await settle(tester, const Duration(milliseconds: 600));
  await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('shots/$name.png'));
}

Future<void> tab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await settle(tester, const Duration(seconds: 1));
}

Future<void> openFirstEvent(WidgetTester tester) async {
  final card = find.text('Flutter Workshop: Your First Mobile App');
  await tester.dragUntilVisible(card, find.byType(CustomScrollView).first, const Offset(0, -300));
  await settle(tester);
  await tester.tap(card.first);
  await settle(tester, const Duration(seconds: 1));
}

Future<void> push(WidgetTester tester, Widget screen) async {
  final nav = Navigator.of(tester.element(find.byType(AppRoot, skipOffstage: false)));
  nav.push(MaterialPageRoute(builder: (_) => screen));
  await settle(tester, const Duration(seconds: 1));
}

Future<void> pop(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(AppRoot, skipOffstage: false))).pop();
  await settle(tester, const Duration(seconds: 1));
}

String cpcId(WidgetTester tester) {
  final c = ProviderScope.containerOf(tester.element(find.byType(Navigator).first));
  return c.read(referenceDataProvider).value!.organizers.firstWhere((o) => o.name == 'Computer and Programming Club').id;
}

void main() {
  setUpAll(_loadFonts);
  const size = Size(1170, 2532); // 390 × 844 logical at 3x, as in the guide
  final prefix = Platform.environment['SCREENS_PREFIX'] ?? '';
  final dark = Platform.environment['SCREENS_DARK'] == '1';
  final prefs = <String, Object>{if (dark) 'theme_choice': 'dark'};

  Future<void> snap(WidgetTester tester, String name) => shot(tester, '$prefix${dark ? 'dark_' : ''}$name');

  testWidgets('landing and sign in', (tester) async {
    await pumpDemoApp(tester, size: size, ratio: 3, extraPrefs: prefs);
    // Visit Sign in first so the logo image is decoded for the landing shot.
    await tapText(tester, 'User Portal');
    await pop(tester);
    await snap(tester, '02_landing');
    await tapText(tester, 'User Portal');
    await snap(tester, '13_sign_in');
    await tapText(tester, 'Forgot password?');
    await snap(tester, '13b_forgot_password');
  });

  testWidgets('create account', (tester) async {
    await pumpDemoApp(tester, size: size, ratio: 3, extraPrefs: prefs);
    await tapText(tester, 'User Portal');
    await tapText(tester, 'Create account');
    await snap(tester, '14_register_email');
    await enterField(tester, 'Official DIU email', 'new.student@s.diu.edu.bd');
    await tapText(tester, 'Send code', last: true);
    await settle(tester, const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).first, '123');
    await snap(tester, '15_code');
    await tester.enterText(find.byType(TextField).first, DemoStore.demoCode);
    await settle(tester, const Duration(seconds: 2));
    await enterField(tester, 'Your name', 'Test Student');
    await snap(tester, '15b_complete_profile');
  });

  testWidgets('user extras', (tester) async {
    await pumpDemoApp(tester, size: size, ratio: 3, extraPrefs: prefs);
    await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
    await tab(tester, 'My Events');
    await tapText(tester, 'Following');
    await snap(tester, '21b_my_events_following');
    await tapText(tester, 'Follow more');
    await snap(tester, '21d_follow_more_sheet');
    await pop(tester);
    await tapText(tester, 'Organizers');
    await snap(tester, '21c_my_events_organizers');
    await push(tester, const InsightsScreen());
    await snap(tester, '23_insights');
    await pop(tester);
    await push(tester, OrganizerPageScreen(organizerId: cpcId(tester)));
    await snap(tester, '20_organizer_page');
    await pop(tester);
    await push(tester, const NotificationSettingsScreen());
    await snap(tester, '24_notification_settings');
    await pop(tester);
    await push(tester, const HelpSupportScreen());
    await snap(tester, '25_help');
    await pop(tester);
    await push(tester, const AboutScreen());
    await snap(tester, '26_about');
    await pop(tester);
    await tab(tester, 'Feed');
    await openFirstEvent(tester);
    await tester.tap(find.byTooltip('More'));
    await settle(tester);
    await tapText(tester, 'Report');
    await snap(tester, '22_report');
  });

  testWidgets('user', (tester) async {
    await pumpDemoApp(tester, size: size, ratio: 3, extraPrefs: prefs);
    await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
    await snap(tester, '16_feed');
    await tab(tester, 'Calendar');
    await snap(tester, '17_calendar');
    await tab(tester, 'My Events');
    await snap(tester, '21_my_events');
    await tab(tester, 'Alerts');
    await snap(tester, '11_alerts_user');
    await tab(tester, 'Settings');
    await snap(tester, '03_settings');
    await tab(tester, 'Feed');
    await openFirstEvent(tester);
    await snap(tester, '06_event_detail');
  });

  testWidgets('organizer admin', (tester) async {
    await pumpDemoApp(tester, size: size, ratio: 3, extraPrefs: prefs);
    await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
    await tab(tester, 'My Club');
    await snap(tester, '19_my_club');
    await tab(tester, 'Alerts');
    await snap(tester, '11_alerts_admin');
    await tab(tester, 'My Club');
    await tapText(tester, 'Create Event');
    await settle(tester, const Duration(seconds: 1));
    await snap(tester, '12_post_event');
    await Scrollable.ensureVisible(tester.element(find.text('Date shown on the card', skipOffstage: false)),
        alignment: 0.72);
    await settle(tester);
    await snap(tester, '12b_post_event_card_date');
  });

  testWidgets('super admin', (tester) async {
    await pumpDemoApp(tester, size: size, ratio: 3, extraPrefs: prefs);
    await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
    await snap(tester, '01_overview');
    await tab(tester, 'Events');
    await snap(tester, '18_events');
    await tab(tester, 'Organizers');
    await snap(tester, '05_organizers');
    await tab(tester, 'Alerts');
    await snap(tester, '04_alerts_super');
    await push(tester, const AppSettingsScreen());
    await snap(tester, '27_app_settings');
    await pop(tester);
    await push(tester, const ActivityLogScreen());
    await snap(tester, '28_activity_log');
    await pop(tester);
    await push(tester, const ReportsScreen());
    await snap(tester, '29_reports');
    await pop(tester);
    await push(tester, const StaffFormScreen(role: UserRole.superAdmin));
    await tester.tap(find.text('Choose Student or Employee').first);
    await settle(tester);
    await tester.tap(find.text('Employee').last);
    await settle(tester);
    await snap(tester, '10_new_admin');
  });
}
