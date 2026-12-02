import 'package:diu_pulse/data/demo/demo_store.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/state/session.dart';
import 'package:diu_pulse/features/my_events/my_events_screen.dart';
import 'package:diu_pulse/features/insights/insights_screen.dart';
import 'package:diu_pulse/features/super_admin/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';

void main() {
  // 1.1: "Saved" became part of Interested (CR-13); the list is My Events →
  // Interested (CR-03.1), a tab for Users.
  testWidgets('Insights lists categories; Interested lists starred events', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
    // CR-07.1.2: Insights is an icon in the top bar.
    await tester.tap(find.byTooltip('Insights'));
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(InsightsScreen), findsOneWidget);
    expect(find.text('Competition'), findsWidgets);
    await tester.pageBack();
    await settle(tester);

    await tapText(tester, 'My Events', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(MyEventsScreen), findsOneWidget);
    expect(find.text('CPC Intra-University Hackathon 2026'), findsOneWidget);
  });

  // 1.1: the Going list and its PDF are removed (CR-13.7), and no role sees
  // how many people are interested (your decision; no counter exists).
  testWidgets('Admin sees no Interested number or names for their event', (tester) async {
    final container = await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
    await tapText(tester, 'My Club', last: true);
    await settle(tester, const Duration(seconds: 1));
    final number = find.textContaining(RegExp(r'Interested: *\d|\d+ (interested|people)', caseSensitive: false));
    expect(number, findsNothing);
    final manage = find.byTooltip('Manage', skipOffstage: false).first;
    await tester.ensureVisible(manage);
    await settle(tester);
    await tester.tap(manage);
    await settle(tester);
    expect(number, findsNothing);
    expect(find.textContaining('not registrations'), findsNothing);
    expect(find.textContaining('Going list'), findsNothing);
    expect(find.byType(DataTable), findsNothing);
    expect(container.read(currentProfileProvider)!.isAdmin, isTrue);
  });

  test('Feed sort has no "Most popular"', () {
    expect(FeedSort.values.map((s) => s.label), ['Soonest first', 'Newly posted']);
  });

  // CR-05.7.1 – the Reported chip is gone; reports open from Overview → "x Reports".
  testWidgets('Report → Super Admin opens it from Overview → Reports', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
    await settle(tester, const Duration(seconds: 1));
    await tapText(tester, '0 Reports');
    expect(find.byType(ReportsScreen), findsOneWidget);
    expect(find.text('No open reports'), findsOneWidget);
  });

  test('Demo sign-in code stays fixed', () {
    expect(DemoStore.demoCode, '123456');
  });
}
