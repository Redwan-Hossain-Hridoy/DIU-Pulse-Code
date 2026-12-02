import 'package:diu_pulse/core/services/app_update.dart';
import 'package:diu_pulse/core/theme/app_theme.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/features/events/event_details_screen.dart';
import 'package:diu_pulse/features/events/event_form_screen.dart';
import 'package:diu_pulse/features/feedback/feedback_widgets.dart';
import 'package:diu_pulse/features/super_admin/activity_log_screen.dart';
import 'package:diu_pulse/features/super_admin/app_settings_screen.dart';
import 'package:diu_pulse/features/super_admin/overview_parts.dart';
import 'package:diu_pulse/features/update/app_update_flow.dart';
import 'package:diu_pulse/state/admin_state.dart';
import 'package:diu_pulse/state/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';
import 'notifications_flow_test.dart' show during;

/// CR-06.4 / B17.3.1 – the new Phase 3 screens at the largest phone font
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

  Future<void> open(WidgetTester tester, Widget screen, {int times = 4}) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute(builder: (_) => screen));
    await settle(tester, const Duration(seconds: 1));
    await scrollThrough(tester, times: times);
    nav.pop();
    await settle(tester);
  }

  Future<ProviderContainer> start(WidgetTester tester, ThemeChoice theme) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    return pumpDemoApp(tester,
        size: const Size(720, 1280), ratio: 2.0, extraPrefs: {'theme_choice': theme.name});
  }

  for (final theme in ThemeChoice.values) {
    testWidgets('Users: Feed strips, rating card, update sheet (${theme.label})', (tester) async {
      final c = await start(tester, theme);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await scrollThrough(tester, times: 3);
      // A past event the person marked Interested asks for a rating.
      final s = c.read(demoStoreProvider);
      final e = s.events.values.firstWhere((x) => x.title == 'CPC Intra-University Hackathon 2026');
      final now = DateTime.now().toUtc();
      s.events[e.id] = EventItem.fromJson({
        ...e.toJson(),
        'starts_at': now.subtract(const Duration(hours: 4)).toIso8601String(),
        'ends_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
      });
      s.interests.putIfAbsent(e.id, () => {})[s.accounts['demo.student@diu.edu.bd']!.profile.id] = now;
      await open(tester, EventDetailsScreen(eventId: e.id), times: 6);
      final ctx = tester.element(find.byType(Scaffold).first);
      unawaitedSheet(ctx);
      await settle(tester);
      expect(find.text('Update available — version 1.2.0'), findsOneWidget);
      await scrollThrough(tester, times: 2);
      await tapText(tester, 'Later');
    });

    testWidgets('Admins: dashboard, duplicate, preview, message dialog, feedback (${theme.label})', (tester) async {
      final c = await start(tester, theme);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      await tapText(tester, 'My Club', last: true);
      await scrollThrough(tester, times: 3);
      final s = c.read(demoStoreProvider);
      final e = s.events.values.firstWhere((x) => x.title == 'CPC Intra-University Hackathon 2026');
      await open(tester, EventFormScreen(duplicateOf: e), times: 2);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute(builder: (_) => EventFormScreen(existing: e)));
      await settle(tester, const Duration(seconds: 1));
      await tapText(tester, 'Preview');
      await scrollThrough(tester, times: 2);
      await tapText(tester, 'See Event details');
      await scrollThrough(tester, times: 4);
      nav.popUntil((r) => r.isFirst);
      await settle(tester);
      await open(tester, FeedbackScreen(event: e), times: 2);
      await open(tester, EventDetailsScreen(eventId: e.id), times: 0);
    });

    testWidgets('Super Admins: Overview, announcement, App settings, Activity Log (${theme.label})', (tester) async {
      final c = await start(tester, theme);
      await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
      await during(tester, c.read(adminRepositoryProvider).updateAppSetting('max_photos', 4));
      await scrollThrough(tester, times: 6);
      await open(tester, const AnnouncementScreen(), times: 2);
      await open(tester, const AppSettingsScreen(), times: 8);
      await open(tester, const ActivityLogScreen(), times: 2);
      await open(tester, const AttentionEventsScreen(drafts: true), times: 2);
      await open(tester, const OrganizersWithoutAdminScreen(), times: 1);
    });
  }
}

void unawaitedSheet(BuildContext context) {
  showUpdateSheet(context, const UpdateConfig(latestVersion: '1.2.0', notes: 'Faster Feed\nFixes for large text'), '1.2.0');
}
