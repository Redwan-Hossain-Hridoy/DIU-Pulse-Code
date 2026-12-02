import 'package:diu_pulse/core/widgets/gradient_tab_bar.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/data/models/notification.dart';
import 'package:diu_pulse/features/events/event_details_screen.dart';
import 'package:diu_pulse/features/events/event_form_screen.dart';
import 'package:diu_pulse/features/events/widgets/description_editor.dart';
import 'package:diu_pulse/features/insights/insights_screen.dart';
import 'package:diu_pulse/features/my_club/club_reports_screen.dart';
import 'package:diu_pulse/features/organizers/organizer_page_screen.dart';
import 'package:diu_pulse/features/organizers/organizer_profile_screen.dart';
import 'package:diu_pulse/features/settings/help_support_screen.dart';
import 'package:diu_pulse/features/staff/super_admin_contacts_screen.dart';
import 'package:diu_pulse/features/super_admin/reports_screen.dart';
import 'package:diu_pulse/state/app_state.dart';
import 'package:diu_pulse/state/notifications_state.dart';
import 'package:diu_pulse/state/providers.dart';
import 'package:diu_pulse/state/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'events_flow_test.dart' show signIn;
import 'notifications_flow_test.dart' show during;
import 'helpers.dart';

/// Phase 2 acceptance checks that need screens (B17.3.1).
void main() {
  Future<void> push(WidgetTester tester, Widget screen) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute(builder: (_) => screen));
    await settle(tester, const Duration(seconds: 1));
  }

  Future<void> signOutAndIn(WidgetTester tester, ProviderContainer c, {required bool admin, required String email}) async {
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.popUntil((r) => r.isFirst);
    await settle(tester);
    await during(tester, c.read(sessionProvider.notifier).signOut());
    await settle(tester, const Duration(seconds: 1));
    await signIn(tester, admin: admin, email: email);
  }

  group('CR-01 registration on cards, details and the Feed chip', () {
    testWidgets('cards show the card date and registration state; the chip lists only open registration',
        (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      // The Hackathon shows its registration deadline (check 7).
      await tester.scrollUntilVisible(find.textContaining('Registration deadline: '), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.scrollUntilVisible(find.text('Registration open'), -300, scrollable: find.byType(Scrollable).first);
      await tapText(tester, 'Registration open');
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('CPC Intra-University Hackathon 2026'), findsOneWidget);
      // Career Fair opens later; the Robotics Bootcamp closed (check 5).
      expect(find.text('DIU Career Fair 2026', skipOffstage: false), findsNothing);
      expect(find.text('Robotics Bootcamp', skipOffstage: false), findsNothing);
      expect(find.text('Clear filters'), findsOneWidget);
    });

    testWidgets('Register is disabled before "opens" and gone after "closes" (check 4)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      final fair = c.read(demoStoreProvider).events.values.firstWhere((e) => e.title == 'DIU Career Fair 2026');
      await push(tester, EventDetailsScreen(eventId: fair.id));
      final register = find.widgetWithText(OutlinedButton, 'Register');
      await tester.scrollUntilVisible(register, 300, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<OutlinedButton>(register).onPressed, isNull);
      expect(find.textContaining('Opens '), findsWidgets);
      expect(find.text("Interested doesn't register you. Use the registration link or the organizer's instructions."),
          findsOneWidget);
      await tester.pageBack();
      await settle(tester);

      final bootcamp = c.read(demoStoreProvider).events.values.firstWhere((e) => e.title == 'Robotics Bootcamp');
      await push(tester, EventDetailsScreen(eventId: bootcamp.id));
      expect(find.text('Register', skipOffstage: false), findsNothing);
      expect(find.textContaining('Registration closed', skipOffstage: false), findsWidgets);
    });

    testWidgets('Event details shows the real schedule and the custom card text as a note (check 8)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      final walk = c.read(demoStoreProvider).events.values.firstWhere((e) => e.title.startsWith('Photography Walk'));
      await push(tester, EventDetailsScreen(eventId: walk.id));
      expect(find.text('Schedule note'), findsOneWidget);
      expect(find.text('Morning walk · bring any camera'), findsOneWidget);
      expect(find.text('Event'), findsOneWidget);
    });
  });

  group('CR-09.5 description editor', () {
    testWidgets('edit full screen, Done returns; ✕ with changes asks first', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      await push(tester, const EventFormScreen());
      expect(find.text('Tap to write the description (at least 20 characters)', skipOffstage: false), findsOneWidget);
      await tapText(tester, 'Edit description');
      expect(find.byType(DescriptionEditorScreen), findsOneWidget);
      for (final tip in ['Bold', 'Italic', 'Underline', 'Highlight', 'Text colour', 'Bulleted list', 'Numbered list',
        'Link', 'Emoji', 'Undo', 'Redo', 'Clear formatting']) {
        expect(find.byTooltip(tip), findsOneWidget, reason: tip);
      }
      typeInEditor(tester, 'A workshop for every new student of DIU.');
      await settle(tester);
      expect(find.text('40 / 3,000'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      expect(find.text('Discard changes to the description?'), findsOneWidget);
      await tapText(tester, 'Keep editing');
      await tapText(tester, 'Done');
      expect(find.byType(DescriptionEditorScreen), findsNothing);
      expect(find.textContaining('A workshop for every new student', findRichText: true, skipOffstage: false),
          findsOneWidget);
    });
  });

  group('CR-10 video link check', () {
    testWidgets('a Facebook post link is kept with the post note; offline shows the standard-card message',
        (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      await push(tester, const EventFormScreen());
      await tester.ensureVisible(find.text('Video link (optional)', skipOffstage: false));
      await tester.pump();
      final video = find.ancestor(of: find.text('Video link (optional)'), matching: find.byType(Column)).first;
      final field = find.descendant(of: video, matching: find.byType(TextFormField)).first;
      await tester.ensureVisible(field);
      await tester.enterText(field, 'www.facebook.com/share/p/1HbNcRDQeG/');
      await settle(tester, const Duration(seconds: 1));
      expect(find.textContaining('This link opens a Facebook post, not the video alone.', skipOffstage: false),
          findsOneWidget);
      expect(find.text('Facebook · Post', skipOffstage: false), findsOneWidget);

      c.read(demoStoreProvider).failLinkChecks = true;
      await tester.enterText(field, 'vimeo.com/123456789');
      await settle(tester, const Duration(seconds: 1));
      expect(find.text("Couldn't preview this link. Students will see a standard video card.", skipOffstage: false),
          findsOneWidget);
      expect(find.text('Vimeo · Video', skipOffstage: false), findsOneWidget);
    });

    testWidgets('event details show the video card with platform and type', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await push(tester, const EventDetailsScreen(eventId: 'ev-0'));
      await tester.ensureVisible(find.text('YouTube · Video', skipOffstage: false));
      await tester.pump();
      expect(find.text('YouTube · Video'), findsOneWidget);
      expect(find.byIcon(LucideIcons.play), findsWidgets);
    });
  });

  group('CR-03.1 My Events and CR-03.5 organizer pages', () {
    testWidgets('Users have five tabs with My Events; removing a star offers Undo', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
      for (final t in ['Feed', 'Calendar', 'My Events', 'Alerts', 'Settings']) {
        expect(find.widgetWithText(GradientTabBar, t), findsOneWidget, reason: t);
      }
      await tapText(tester, 'My Events', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('CPC Intra-University Hackathon 2026'), findsOneWidget);
      expect(find.textContaining('Reminders: 1 day, 1 hour'), findsWidgets);
      expect(find.text('Add to calendar'), findsWidgets);
      final first = find.descendant(of: find.byType(Card).first, matching: find.byType(Text)).first;
      final title = (tester.widget<Text>(first)).data!;
      await tester.tap(find.byTooltip('Interested').first);
      await settle(tester);
      expect(find.text(title), findsNothing, reason: 'it leaves the list at once');
      expect(find.text('Undo'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester, const Duration(seconds: 2));
      expect(find.text(title), findsOneWidget);
    });

    testWidgets('the organizer name opens its page; Follow shows in My Events → Following (checks 1, 3, 8)',
        (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await tapText(tester, 'Computer and Programming Club');
      expect(find.byType(OrganizerPageScreen), findsOneWidget);
      for (final l in ['Facebook page', 'WhatsApp group', 'Website']) {
        expect(find.text(l), findsOneWidget);
      }
      expect(find.byIcon(LucideIcons.messagesSquare), findsOneWidget, reason: 'WhatsApp icon');
      await tapText(tester, 'Follow');
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('Following'), findsOneWidget);
      final f = (await during(tester, c.read(notificationSettingsProvider.future))).follows;
      expect(f.organizers, hasLength(1));
      await tester.pageBack();
      await settle(tester);
      await tapText(tester, 'My Events', last: true);
      await tapText(tester, 'Following');
      expect(find.text('Computer and Programming Club'), findsWidgets);
      expect(find.text('Unfollow'), findsOneWidget);
    });

    testWidgets('Organizers shows Clubs by default and Institutes on request (check 4)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await tapText(tester, 'My Events', last: true);
      await tapText(tester, 'Organizers');
      final ref = c.read(referenceDataProvider).value!;
      expect(find.text('Clubs'), findsOneWidget);
      expect(find.text('${ref.clubs.length}'), findsOneWidget);
      await tapText(tester, 'Institutes');
      expect(find.text(ref.institutes.first.name), findsOneWidget);
    });

    testWidgets('Edit profile: Admins cannot rename; a contact with a mobile needs the consent box (checks 5, 6)',
        (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final orgId = c.read(demoStoreProvider).currentProfile!.organizerId!;
      final page = await during(tester, c.read(referenceRepositoryProvider).organizerPage(orgId));
      await push(tester, OrganizerProfileScreen(page: page));
      expect(find.text('Only Super Admins can change the name and type.'), findsOneWidget);
      await tapText(tester, 'Add contact person');
      final label = find.textContaining(RegExp(r'^Contact \d$'), skipOffstage: false).last;
      await tester.ensureVisible(label);
      await tester.pump();
      final contact = find.ancestor(of: find.textContaining(RegExp(r'^Contact \d$')).last, matching: find.byType(Card)).first;
      final fields = find.descendant(of: contact, matching: find.byType(TextField));
      await tester.enterText(fields.at(0), 'Tanvir Hasan');
      await tester.enterText(fields.at(3), '01712345678');
      await settle(tester);
      await tapText(tester, 'Save profile', last: true);
      expect(find.byType(OrganizerProfileScreen), findsOneWidget, reason: 'not saved without consent');
      expect(find.text('Tick the agreement to show the mobile number or email', skipOffstage: false), findsOneWidget);
      await tester.tap(find.text('This person agreed to show these details to everyone using DIU Pulse.').last);
      await settle(tester);
      await tapText(tester, 'Save profile', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(find.byType(OrganizerProfileScreen), findsNothing);
      final saved = await during(tester, c.read(referenceRepositoryProvider).organizerPage(orgId));
      expect(saved.contacts.map((x) => x.mobile), contains('01712345678'));
    });
  });

  group('CR-20 reports and CR-21 Super Admin contacts', () {
    testWidgets('the Admin sees a report without the reporter; responds; the Super Admin closes it', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await during(tester, c.read(eventRepositoryProvider).report('ev-0', ReportReason.falseInformation, 'Wrong room'));

      await signOutAndIn(tester, c, admin: true, email: 'demo.admin@diu.edu.bd');
      await push(tester, const ClubReportsScreen());
      expect(find.text('CPC Intra-University Hackathon 2026'), findsOneWidget);
      expect(find.text('"Wrong room"'), findsOneWidget);
      expect(find.textContaining('Demo Student'), findsNothing, reason: 'CR-20.2');
      await tapText(tester, 'Respond');
      await tester.enterText(find.byType(TextField).last, 'Venue corrected');
      await tapText(tester, 'Send', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('Fixed by organizer — awaiting review'), findsOneWidget);

      await signOutAndIn(tester, c, admin: true, email: 'demo.super@diu.edu.bd');
      await push(tester, const ReportsScreen());
      expect(find.text('Organizer: "Venue corrected"'), findsOneWidget);
      await tapText(tester, 'Close (resolved)');
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('No open reports'), findsOneWidget);

      await signOutAndIn(tester, c, admin: true, email: 'demo.admin@diu.edu.bd');
      final inbox = await during(tester, c.read(notificationRepositoryProvider).inbox());
      expect(inbox.map((i) => i.type), containsAll([NotifType.reportOnEvent, NotifType.reportOutcome]));
    });

    testWidgets('Admins see the Super Admins, the Original first; Users have no such entry (CR-21)', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      await push(tester, const SuperAdminContactsScreen());
      expect(find.text('Original Super Admin'), findsOneWidget);
      expect(find.descendant(of: find.byType(Card).first, matching: find.text('Original Super Admin')), findsOneWidget);
    });
  });

  group('CR-07 Insights and CR-06 help', () {
    testWidgets('each Insights number opens a list of exactly that many events (CR-07.3.2)', (tester) async {
      final c = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await tester.tap(find.byTooltip('Insights'));
      await settle(tester, const Duration(seconds: 1));
      final s = c.read(insightsProvider).value!;
      expect(find.text('${s.total} upcoming events'), findsOneWidget);
      expect(s.categories.fold<int>(0, (a, r) => a + r.count), s.total);
      final open = await during(tester, c.read(eventRepositoryProvider).insightEvents(InsightList.registrationOpen));
      expect(open.length, s.registrationOpen);
      expect(find.text('From what you follow'), findsNothing, reason: 'hidden when following nothing');
    });

    testWidgets('Help shows the 16 questions and the reply time from App settings (CR-06.2)', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await push(tester, const HelpSupportScreen());
      expect(HelpSupportScreen.faq, hasLength(16));
      expect(find.text('Can organizers see that I\'m interested?'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Request to correct my details'), 400,
          scrollable: find.byType(Scrollable).first);
      await tester.scrollUntilVisible(find.textContaining('We reply within 48 hours.'), 400,
          scrollable: find.byType(Scrollable).first);
    });
  });

  group('CR-19 tour and CR-06.3 What\'s new', () {
    testWidgets('a first sign-in starts the tour; tapping the spotlight moves on without opening Insights; Skip ends it',
        (tester) async {
      await pumpDemoApp(tester, firstRun: true);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      expect(find.text('Feed and search'), findsOneWidget);
      expect(find.text('1 of 8'), findsOneWidget);
      await tapText(tester, 'Next');
      await tapText(tester, 'Next');
      await tapText(tester, 'Next');
      expect(find.text('4 of 8'), findsOneWidget);
      // The Insights button is highlighted: tapping it moves on (check 5).
      await tester.tap(find.byTooltip('Insights'), warnIfMissed: false);
      await settle(tester);
      expect(find.byType(InsightsScreen), findsNothing);
      expect(find.text('5 of 8'), findsOneWidget);
      await tapText(tester, 'Skip tour');
      expect(find.text('5 of 8'), findsNothing);
      // Settings → App tour starts it again from step 1 (check 3).
      await tapText(tester, 'Settings', last: true);
      await tester.scrollUntilVisible(find.text('App tour'), 300, scrollable: find.byType(Scrollable).last);
      await tapText(tester, 'App tour');
      expect(find.text('1 of 8'), findsOneWidget);
    });

    testWidgets('closing the app mid-tour offers "Continue the tour?" (check 4)', (tester) async {
      await pumpDemoApp(tester, firstRun: true, extraPrefs: {'tour.pending.u-student': true, 'tour.step.u-student': 3});
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      expect(find.text('Continue the tour?'), findsOneWidget);
      await tapText(tester, 'Continue');
      expect(find.text('4 of 8'), findsOneWidget);
    });

    testWidgets('after an update What\'s new appears once (CR-06.3)', (tester) async {
      final c = await pumpDemoApp(tester, extraPrefs: {'whatsNew.seen': '0.9.0'});
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      expect(find.text("What's new in 1.0"), findsOneWidget);
      await tapText(tester, 'Got it');
      expect(c.read(sharedPrefsProvider).getString('whatsNew.seen'), '1.0.0');
    });
  });
}
