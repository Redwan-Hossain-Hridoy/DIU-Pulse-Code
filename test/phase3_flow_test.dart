import 'package:diu_pulse/core/services/app_update.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/data/models/notification.dart';
import 'package:diu_pulse/features/events/event_details_screen.dart';
import 'package:diu_pulse/features/events/event_form_screen.dart';
import 'package:diu_pulse/features/feedback/feedback_widgets.dart';
import 'package:diu_pulse/features/super_admin/activity_log_screen.dart';
import 'package:diu_pulse/features/super_admin/app_settings_screen.dart';
import 'package:diu_pulse/features/super_admin/overview_parts.dart';
import 'package:diu_pulse/features/super_admin/reports_screen.dart';
import 'package:diu_pulse/features/update/app_update_flow.dart';
import 'package:diu_pulse/state/admin_state.dart';
import 'package:diu_pulse/state/providers.dart';
import 'package:diu_pulse/state/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';
import 'notifications_flow_test.dart' show during;

/// Phase 3 acceptance checks that need screens (B17.3.1).
void main() {
  Future<void> push(WidgetTester tester, Widget screen) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute(builder: (_) => screen));
    await settle(tester, const Duration(seconds: 1));
  }

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await settle(tester);
    await tester.tap(f);
    await settle(tester);
  }

  String idOf(ProviderContainer c, String email) => c.read(demoStoreProvider).accounts[email]!.profile.id;

  /// Moves an event into the past (ended 2 hours ago) with the given person interested.
  EventItem endEvent(ProviderContainer c, String title, String interestedEmail) {
    final s = c.read(demoStoreProvider);
    final e = s.events.values.firstWhere((x) => x.title.startsWith(title));
    final now = DateTime.now().toUtc();
    s.events[e.id] = EventItem.fromJson({
      ...e.toJson(),
      'starts_at': now.subtract(const Duration(hours: 4)).toIso8601String(),
      'ends_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
      'status': 'published',
    });
    s.interests.putIfAbsent(e.id, () => {})[idOf(c, interestedEmail)] = now.subtract(const Duration(days: 1));
    return s.events[e.id]!;
  }

  group('CR-04 My Club', () {
    testWidgets('three cards, no Interested number; Drafts lists only drafts (CR-04.1, D-1.1-8)', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      await tapText(tester, 'My Club', last: true);
      await settle(tester, const Duration(seconds: 1));
      for (final label in ['Upcoming events', 'Drafts', 'Reports']) {
        expect(find.text(label, skipOffstage: false), findsWidgets, reason: label);
      }
      expect(find.textContaining(RegExp(r'Interested \(upcoming\)|\d+ interested', caseSensitive: false)), findsNothing);
      await tapVisible(tester, find.text('Drafts', skipOffstage: false).first);
      expect(find.textContaining('PUBLISHED ·', skipOffstage: false), findsNothing);
      expect(find.textContaining('DRAFTS ·', skipOffstage: false), findsOneWidget);
    });

    testWidgets('Duplicate opens a draft with "(copy)" and empty dates; saving makes a new event (CR-04.2)',
        (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final s = c.read(demoStoreProvider);
      final original = s.events.values.firstWhere((e) => e.title == 'CPC Intra-University Hackathon 2026');
      final before = s.events.length;
      await push(tester, EventFormScreen(duplicateOf: original));
      expect(find.text('CPC Intra-University Hackathon 2026 (copy)', skipOffstage: false), findsWidgets);
      expect(find.text('Create Event'), findsOneWidget);
      await tapText(tester, 'Save draft');
      expect(find.textContaining('start', skipOffstage: false), findsWidgets, reason: 'the start date is empty');
      expect(s.events.length, before);
      // Start date through the pickers (the +1 week chips were removed, D-1.1-17).
      await tapVisible(tester, find.text('Choose date and time', skipOffstage: false).first);
      await tester.tap(find.byTooltip('Switch to input'));
      await settle(tester);
      final day = DateTime.now().add(const Duration(days: 7));
      String two(int n) => n.toString().padLeft(2, '0');
      await tester.enterText(find.byType(TextField).last, '${two(day.month)}/${two(day.day)}/${day.year}');
      await tester.tap(find.text('OK'));
      await settle(tester);
      await tester.tap(find.text('OK'));
      await settle(tester);
      // The card option is copied without its dates: with "Registration deadline" the
      // form asks for the deadline, so this copy shows the event date instead.
      expect(find.text('1 thing to fix: Date shown on the card', skipOffstage: false), findsOneWidget);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Event date', skipOffstage: false));
      await tapText(tester, 'Save draft');
      await settle(tester, const Duration(seconds: 2));
      expect(s.events.length, before + 1);
      final copy = s.events.values.firstWhere((e) => e.title.endsWith('(copy)'));
      expect(copy.isDraft, isTrue);
      expect(copy.registrationClosesAt, isNull);
      expect(s.interests[copy.id] ?? const {}, isEmpty, reason: 'Interested marks are never copied');
      expect(copy.photos.map((p) => p.id).toSet().intersection(original.photos.map((p) => p.id).toSet()), isEmpty);
    });

    testWidgets('Preview shows the card and details without saving (CR-04.3)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final s = c.read(demoStoreProvider);
      final e = s.events.values.firstWhere((x) => x.title == 'CPC Intra-University Hackathon 2026');
      final before = s.events.length;
      await push(tester, EventFormScreen(existing: e));
      await tapText(tester, 'Preview');
      expect(find.text('Preview — this is how students see it. Nothing is saved.'), findsOneWidget);
      expect(find.text('CPC Intra-University Hackathon 2026'), findsWidgets);
      await tapText(tester, 'See Event details');
      expect(find.byType(EventDetailsScreen), findsOneWidget);
      expect(find.text('Preview — this is how students see it. Nothing is saved.', skipOffstage: false), findsNWidgets(2));
      await tester.pageBack();
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      expect(find.byType(EventFormScreen), findsOneWidget);
      expect(find.text('CPC Intra-University Hackathon 2026', skipOffstage: false), findsWidgets);
      expect(s.events.length, before);
    });

    testWidgets('Message interested people: confirmation without a number; a fourth message is refused (CR-04.4)',
        (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final s = c.read(demoStoreProvider);
      final e = s.events.values.firstWhere((x) => x.title == 'CPC Intra-University Hackathon 2026');
      s.interests.putIfAbsent(e.id, () => {})[idOf(c, 'demo.student@diu.edu.bd')] = DateTime.now().toUtc();
      await push(tester, EventDetailsScreen(eventId: e.id));
      await tester.tap(find.byTooltip('Manage event'));
      await settle(tester);
      await tapVisible(tester, find.text('Message interested people'));
      await tester.enterText(find.byType(TextField).last, 'Room changed to 702');
      await settle(tester);
      await tapText(tester, 'Next');
      expect(find.text('This will notify everyone who marked this event Interested.'), findsOneWidget);
      await tapText(tester, 'Send');
      await settle(tester, const Duration(seconds: 1));
      expect(s.messages[e.id]!.single.body, 'Room changed to 702');
      expect(
          s.notices.items.any((n) =>
              n.type == NotifType.organizerMessage && n.users.contains(idOf(c, 'demo.student@diu.edu.bd'))),
          isTrue);
      await tester.ensureVisible(find.text('Messages to interested people · 1', skipOffstage: false));
      expect(find.text('Messages to interested people · 1'), findsOneWidget);
      final repo = c.read(eventRepositoryProvider);
      await during(tester, repo.sendEventMessage(e.id, 'Two'));
      await during(tester, repo.sendEventMessage(e.id, 'Three'));
      Object? error;
      await during(tester, repo.sendEventMessage(e.id, 'Four').catchError((Object x) {
        error = x;
      }));
      expect('$error', contains('at most 3 messages'));
    });
  });

  group('CR-03.6 feedback', () {
    testWidgets('an interested person rates after the end; the admin sees the average and numbered comments',
        (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      final e = endEvent(c, 'CPC Intra-University Hackathon 2026', 'demo.student@diu.edu.bd');
      await push(tester, EventDetailsScreen(eventId: e.id));
      final how = find.text('How was ${e.title}?', skipOffstage: false);
      await tester.ensureVisible(how);
      expect(how, findsOneWidget);
      await tapVisible(tester, find.byTooltip('4 stars'));
      await tester.enterText(find.widgetWithText(TextField, 'Comment (optional)'), 'Great contest');
      await tapVisible(tester, find.text('Send rating'));
      await settle(tester, const Duration(seconds: 1));
      expect(find.textContaining('You rated it 4 ★'), findsOneWidget);
      // A person who did not mark it Interested is not asked.
      final repo = c.read(eventRepositoryProvider);
      expect(c.read(demoStoreProvider).feedback[e.id]!.length, 1);

      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.popUntil((r) => r.isFirst);
      await settle(tester);
      await during(tester, c.read(sessionProvider.notifier).signOut());
      await settle(tester, const Duration(seconds: 1));
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final s = await during(tester, repo.feedbackSummary(e.id));
      expect(s.label, '4.0 ★ from 1 rating');
      expect(s.comments.single.number, 1);
      await push(tester, FeedbackScreen(event: e));
      expect(find.text('4.0 ★ from 1 rating'), findsOneWidget);
      expect(find.text('Great contest'), findsOneWidget);
      expect(find.textContaining('Demo Student'), findsNothing, reason: 'never who wrote it');
      await tester.tap(find.byTooltip('Hide comment'));
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('Comments · 0'), findsOneWidget);
      expect(find.text('4.0 ★ from 1 rating'), findsOneWidget, reason: 'the rating still counts');
    });
  });

  group('CR-05 Super Admin', () {
    testWidgets('Overview: Needs attention, chart, top organizers, no Super Admins chip; Events has no Reported chip',
        (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
      await settle(tester, const Duration(seconds: 1));
      // Guide v2: the next-event card and At a glance come first.
      await tester.scrollUntilVisible(find.text('Needs attention'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Needs attention'), findsOneWidget);
      expect(find.textContaining('Super Admins'), findsNothing);
      for (final t in ['Organizers without an Admin', 'Suspended Admins', 'Starting in 24 h']) {
        expect(find.text(t, skipOffstage: false), findsOneWidget, reason: t);
      }
      final list = find.byType(Scrollable).first;
      // The actions sit under Needs attention, whose height depends on the time of day.
      await tester.scrollUntilVisible(find.text('Announcement'), 300, scrollable: list);
      expect(find.text('Announcement'), findsOneWidget);
      expect(find.text('Download report'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Events published per week'), 300, scrollable: list);
      await tester.scrollUntilVisible(find.text('Top organizers this month'), 300, scrollable: list);
      await tester.scrollUntilVisible(find.textContaining(RegExp(r'^\d+ Reports$')), -300, scrollable: list);
      await tapVisible(tester, find.textContaining(RegExp(r'^\d+ Reports$'), skipOffstage: false).first);
      expect(find.byType(ReportsScreen), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      await tapText(tester, 'Events', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(find.textContaining('Reported'), findsNothing);
      expect(find.byTooltip('Insights'), findsWidgets);
    });

    testWidgets('Unpublish hides the event at once and tells its admins (CR-05.2)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      final s = c.read(demoStoreProvider);
      final e = s.events.values.firstWhere((x) => x.title == 'CPC Intra-University Hackathon 2026');
      await during(tester, c.read(eventRepositoryProvider).report(e.id, ReportReason.falseInformation, 'Wrong date'));
      s.currentEmail = 'demo.super@diu.edu.bd';
      await push(tester, const ReportsScreen());
      await tapVisible(tester, find.text('Unpublish').first);
      await tester.enterText(find.byType(TextField).last, 'The date is wrong — please fix it');
      await settle(tester);
      await tapText(tester, 'Unpublish', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(s.events[e.id]!.isDraft, isTrue);
      expect(s.events[e.id]!.unpublishReason, 'The date is wrong — please fix it');
      expect(s.notices.items.any((n) => n.title == 'Unpublished for review: ${e.title}'), isTrue);
      expect(s.notices.items.where((n) => n.type == NotifType.eventCancelled && n.eventId == e.id), isEmpty,
          reason: 'interested people get no alert');
    });

    testWidgets('Announcement: "This will notify all N people"; a second one the same day is refused (CR-05.3)',
        (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
      await push(tester, const AnnouncementScreen());
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Campus closed tomorrow');
      await tester.enterText(find.widgetWithText(TextField, 'Text'), 'The campus is closed tomorrow for maintenance.');
      await settle(tester);
      await tapText(tester, 'Send announcement');
      await settle(tester, const Duration(seconds: 1));
      final n = c.read(demoStoreProvider).accounts.values.where((a) => !a.profile.suspended).length;
      expect(find.text('This will notify all $n people. Only one announcement can be sent per day.'), findsOneWidget);
      await tapText(tester, 'Send', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(c.read(demoStoreProvider).announcements, hasLength(1));
      Object? error;
      await during(
          tester,
          c.read(adminRepositoryProvider).sendAnnouncement(title: 'Again', body: 'A second one.').catchError((Object x) {
            error = x;
          }));
      expect('$error', contains('one announcement'));
    });

    testWidgets('App settings: allowed values are enforced and saved (CR-05.5)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
      await push(tester, const AppSettingsScreen());
      await tapText(tester, 'Maximum days ahead');
      await tester.enterText(find.byType(TextField).last, '70');
      await tapText(tester, 'Save');
      expect(find.text('Use a value from 14 to 60.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '30');
      await tapText(tester, 'Save');
      await settle(tester, const Duration(seconds: 1));
      expect(c.read(demoStoreProvider).limits.maxLeadDays, 30);
      expect(c.read(demoStoreProvider).config['max_lead_days'], 30);
    });

    testWidgets('Activity Log: type filter and search (CR-05.6)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
      await during(tester, c.read(adminRepositoryProvider).updateAppSetting('max_photos', 4));
      await push(tester, const ActivityLogScreen());
      expect(find.text('Settings'), findsWidgets);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Settings'));
      await settle(tester, const Duration(seconds: 1));
      expect(find.textContaining('changed max_photos from 5 to 4'), findsOneWidget);
      expect(find.byTooltip('Export as PDF'), findsOneWidget);
    });
  });

  group('CR-01.7 and CR-25', () {
    testWidgets('"Registration closing soon" in the Feed; hidden while a filter is active', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      expect(find.text('Registration closing soon', skipOffstage: false), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Registration open'), 300, scrollable: find.byType(Scrollable).first);
      await tapText(tester, 'Registration open');
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('Registration closing soon', skipOffstage: false), findsNothing);
    });

    testWidgets('"Update available — version 1.2.0" with the notes; Later (CR-25.3)', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  final later = await showUpdateSheet(
                      context, const UpdateConfig(latestVersion: '1.2.0', notes: 'Faster Feed\nFixes'), '1.2.0');
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('later=$later')));
                },
                child: const Text('check'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('check'));
      await tester.pumpAndSettle();
      expect(find.text('Update available — version 1.2.0'), findsOneWidget);
      expect(find.text('Faster Feed'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.text('later=true'), findsOneWidget);
    });
  });
}
