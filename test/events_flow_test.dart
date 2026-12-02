import 'package:diu_pulse/data/demo/demo_store.dart';
import 'package:diu_pulse/features/calendar/calendar_screen.dart';
import 'package:diu_pulse/features/events/event_details_screen.dart';
import 'package:diu_pulse/features/events/event_form_screen.dart';
import 'package:diu_pulse/features/events/widgets/event_widgets.dart';
import 'package:diu_pulse/features/my_club/my_club_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> signIn(WidgetTester tester, {required bool admin, required String email}) async {
  await tapText(tester, admin ? 'Admin Portal' : 'User Portal');
  await enterField(tester, 'Email', email);
  await enterField(tester, 'Password', DemoStore.demoPassword);
  await tapText(tester, 'Sign in', last: true);
  await settle(tester, const Duration(seconds: 2));
}

void main() {
  // 1.1: one Interested button replaces Going and Saved (CR-13); Users
  // never see the count (CR-13.4).
  testWidgets('Feed lists events; details open; Interested toggles', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
    await settle(tester, const Duration(seconds: 1));
    // The cards come below "Happening today" and "Registration closing soon".
    await tester.scrollUntilVisible(find.byType(EventCard), 250, scrollable: find.byType(Scrollable).first);
    expect(find.byType(EventCard), findsWidgets);
    // Drafts never appear for Users.
    expect(find.text('CPC Code Sprint (draft)'), findsNothing);

    final card = find.text('Flutter Workshop: Your First Mobile App');
    await tester.dragUntilVisible(card, find.byType(CustomScrollView), const Offset(0, -300));
    await settle(tester);
    await tester.tap(card.first);
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(EventDetailsScreen), findsOneWidget);
    expect(find.textContaining('Going'), findsNothing);
    // Student2 is already interested in the demo data → remove, then mark again.
    await tester.tap(find.textContaining('tap to remove'));
    await settle(tester, const Duration(seconds: 1));
    expect(find.textContaining('tap to remove'), findsNothing);
    await tester.tap(find.ancestor(of: find.text('Interested'), matching: find.bySubtype<ElevatedButton>()));
    await settle(tester, const Duration(seconds: 1));
    expect(find.textContaining('tap to remove'), findsOneWidget);
    expect(find.textContaining('people'), findsNothing); // no count for anyone
    await settle(tester, const Duration(seconds: 2)); // let the refresh timer finish
  });

  testWidgets('Calendar shows the month grid and legend', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
    await tapText(tester, 'Calendar', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(MonthCalendar), findsOneWidget);
    expect(find.text('Interested'), findsWidgets);
  });

  testWidgets('Admin: My Club shows drafts; create and publish an event', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
    await tapText(tester, 'My Club', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(MyClubScreen), findsOneWidget);
    // Phase 2: the header card has Edit profile, View page and Reports too.
    await tester.scrollUntilVisible(find.text('CPC Code Sprint (draft)'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('CPC Code Sprint (draft)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Create Event'), -400, scrollable: find.byType(Scrollable).first);

    await tapText(tester, 'Create Event');
    expect(find.byType(EventFormScreen), findsOneWidget);
    // Category
    await tapText(tester, 'Choose a category');
    await tester.enterText(find.widgetWithText(TextField, 'Search…'), 'Tech');
    await settle(tester);
    await tester.tap(find.text('Tech').last);
    await settle(tester);
    await enterField(tester, 'Title', 'Test Event From Widget Test');
    await enterField(tester, 'Venue', 'Lab 9');
    // Publishing without a date shows the error.
    await tapText(tester, 'Publish', last: true);
    expect(find.text('Choose the start date and time'), findsOneWidget);
  });

  testWidgets('Super Admin Events tab shows drafts and Post Event', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
    await tapText(tester, 'Events', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.text('Post Event'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('CPC Code Sprint (draft)'), 400,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('CPC Code Sprint (draft)'), findsOneWidget);
  });
}
