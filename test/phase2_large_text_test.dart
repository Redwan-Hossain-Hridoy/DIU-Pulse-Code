import 'package:diu_pulse/core/theme/app_theme.dart';
import 'package:diu_pulse/features/events/event_details_screen.dart';
import 'package:diu_pulse/features/events/event_form_screen.dart';
import 'package:diu_pulse/features/my_club/club_reports_screen.dart';
import 'package:diu_pulse/features/organizers/organizer_page_screen.dart';
import 'package:diu_pulse/features/organizers/organizer_profile_screen.dart';
import 'package:diu_pulse/features/settings/help_support_screen.dart';
import 'package:diu_pulse/features/staff/super_admin_contacts_screen.dart';
import 'package:diu_pulse/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';
import 'notifications_flow_test.dart' show during;

/// CR-06.4 / B17.3.1 – the new Phase 2 screens at the largest phone font
/// size (200 %) on a small phone (360 × 640) in all three themes. Flutter
/// reports any overflow as an exception, which fails the test.
void main() {
  final vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);

  Future<void> scrollThrough(WidgetTester tester, {int times = 4}) async {
    for (var i = 0; i < times; i++) {
      if (vertical.evaluate().isEmpty) return;
      await tester.drag(vertical.last, const Offset(0, -450), warnIfMissed: false);
      await settle(tester, const Duration(milliseconds: 400));
    }
  }

  Future<void> open(WidgetTester tester, Widget screen) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute(builder: (_) => screen));
    await settle(tester, const Duration(seconds: 1));
    await scrollThrough(tester);
    nav.pop();
    await settle(tester);
  }

  for (final theme in ThemeChoice.values) {
    testWidgets('Users: Feed chip, My Events, organizer page, Insights, Help, details (${theme.label})',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpDemoApp(tester,
          size: const Size(720, 1280),
          ratio: 2.0,
          extraPrefs: {'theme_choice': theme.name, 'whatsNew.seen': '0.9.0'});
      await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
      // CR-06.3 – What's new after an update.
      expect(find.text("What's new in 1.0"), findsOneWidget);
      await tapText(tester, 'Got it');
      await tapText(tester, 'Registration open');
      await scrollThrough(tester, times: 2);
      await tapText(tester, 'Clear filters');

      await tapText(tester, 'My Events', last: true);
      await scrollThrough(tester, times: 2);
      await tapText(tester, 'Following');
      await tapText(tester, 'Organizers');
      await scrollThrough(tester, times: 2);

      await open(tester, OrganizerPageScreen(organizerId: (await _cpcId(tester))));
      await open(tester, const EventDetailsScreen(eventId: 'ev-0'));
      await open(tester, const HelpSupportScreen());

      await tapText(tester, 'Feed', last: true);
      // Guide v2, section 7 – tapping the open tab scrolls it back to the
      // top, where the header with Insights is.
      await tapText(tester, 'Feed', last: true);
      await tester.tap(find.byTooltip('Insights'));
      await settle(tester, const Duration(seconds: 1));
      await scrollThrough(tester, times: 2);
      await tapText(tester, 'Registration open');
      await scrollThrough(tester, times: 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Admins: event form with the new fields, description editor, Edit profile, Reports (${theme.label})',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final container = await pumpDemoApp(tester,
          size: const Size(720, 1280), ratio: 2.0, extraPrefs: {'theme_choice': theme.name});
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');

      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute(builder: (_) => const EventFormScreen()));
      await settle(tester, const Duration(seconds: 1));
      await tapText(tester, 'Publish', last: true);
      await scrollThrough(tester, times: 8);
      await tapText(tester, 'Edit description');
      typeInEditor(tester, 'A long description to see the editor and its toolbar at the largest text size.');
      await settle(tester);
      // The toolbar scrolls sideways with large text.
      await tester.ensureVisible(find.byTooltip('Text colour'));
      await tester.pump();
      await tester.tap(find.byTooltip('Text colour'));
      await settle(tester);
      await tapText(tester, 'Default');
      await tapText(tester, 'Done');
      // System back: the form asks before discarding (CR-09.1.3).
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tapText(tester, 'Discard');

      final orgId = container.read(demoStoreProvider).currentProfile!.organizerId!;
      final page = await during(tester, container.read(referenceRepositoryProvider).organizerPage(orgId));
      await open(tester, OrganizerProfileScreen(page: page));
      await open(tester, const ClubReportsScreen());
      await open(tester, const SuperAdminContactsScreen());
      expect(tester.takeException(), isNull);
    });

    testWidgets('the tour card at 200 % (${theme.label})', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpDemoApp(tester,
          firstRun: true, size: const Size(720, 1280), ratio: 2.0, extraPrefs: {'theme_choice': theme.name});
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      for (var i = 0; i < 7; i++) {
        await tapText(tester, 'Next');
      }
      expect(find.text('8 of 8'), findsOneWidget);
      await tapText(tester, 'Done');
      expect(tester.takeException(), isNull);
    });
  }
}

Future<String> _cpcId(WidgetTester tester) async {
  final c = ProviderScope.containerOf(tester.element(find.byType(Navigator).first));
  return c.read(referenceDataProvider).value!.organizers.firstWhere((o) => o.name == 'Computer and Programming Club').id;
}
