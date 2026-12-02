import 'package:diu_pulse/core/utils/haptics.dart';
import 'package:diu_pulse/features/events/event_details_screen.dart';
import 'package:diu_pulse/features/notifications/alerts_screen.dart';
import 'package:diu_pulse/features/notifications/notification_settings_screen.dart';
import 'package:diu_pulse/state/notifications_state.dart';
import 'package:diu_pulse/state/providers.dart';
import 'package:diu_pulse/state/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';

/// Awaits [f] while pumping frames (demo latency uses timers).
Future<T> during<T>(WidgetTester tester, Future<T> f) async {
  await settle(tester, const Duration(seconds: 2));
  return f;
}

void main() {
  testWidgets('Alerts: badge, open the event, mark all as read', (tester) async {
    final container = await pumpDemoApp(tester);
    await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
    await settle(tester, const Duration(seconds: 1));
    expect(container.read(unreadCountProvider), greaterThan(0), reason: 'seeded alerts are unread');

    await tapText(tester, 'Alerts', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(AlertsScreen), findsOneWidget);
    expect(find.text('Cancelled: Chess Open 2026'), findsOneWidget);

    await tester.tap(find.text('Cancelled: Chess Open 2026'));
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(EventDetailsScreen), findsOneWidget);
    await tester.pageBack();
    await settle(tester);

    await tester.tap(find.byTooltip('Mark all as read'));
    await settle(tester);
    expect(container.read(unreadCountProvider), 0);
    expect(find.byType(AlertTile), findsWidgets);
  });

  testWidgets('Notification settings: master switch, follows and touch haptics', (tester) async {
    final container = await pumpDemoApp(tester);
    await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
    await tapText(tester, 'Settings', last: true);
    await tapText(tester, 'Notification settings');
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(NotificationSettingsScreen), findsOneWidget);
    expect(find.text('GENERAL'), findsOneWidget);

    // CR-24.3: frequency is three cards.
    expect(find.text('Every new event, update and reminder'), findsOneWidget);

    // Follow one organizer.
    await tester.scrollUntilVisible(find.text('Organizers'), 300, scrollable: find.byType(Scrollable).last);
    await tapText(tester, 'Organizers');
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Computer and');
    await settle(tester);
    await tester.tap(find.text('Computer and Programming Club').last);
    await settle(tester);
    await tapText(tester, 'Save (1 selected)');
    await settle(tester, const Duration(seconds: 1));
    final saved = container.read(notificationSettingsProvider).value!;
    expect(saved.follows.organizers, hasLength(1));
    expect(find.text('Computer and Programming Club'), findsOneWidget);

    // Touch haptics off is applied at once.
    await tester.drag(find.byType(ListView).last, const Offset(0, 3000));
    await settle(tester);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Touch haptics'));
    await settle(tester);
    expect(Haptics.enabled, isFalse);
    expect(container.read(notificationSettingsProvider).value!.prefs.touchHaptics, isFalse);

    // Master switch off.
    await tester.tap(find.widgetWithText(SwitchListTile, 'Notifications'));
    await settle(tester);
    expect(find.text('Off — only the Alerts list is kept'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -3000));
    await settle(tester);
    expect(find.text('ADMIN'), findsNothing, reason: 'Users do not see admin alerts');
    expect(find.textContaining('kept in Alerts for 30 days'), findsOneWidget);
    Haptics.enabled = true;
  });

  testWidgets('A co-admin cancels an event → interested users and the other admin are told', (tester) async {
    final container = await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.admin2@diu.edu.bd');
    await during(tester, container.read(eventRepositoryProvider).cancel('ev-0', 'Lab maintenance on that day.'));
    await during(tester, container.read(sessionProvider.notifier).signOut());
    await settle(tester, const Duration(seconds: 1));

    await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
    await tapText(tester, 'Alerts', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.text('Cancelled: CPC Intra-University Hackathon 2026'), findsOneWidget);
    expect(find.text('Reason: Lab maintenance on that day.'), findsOneWidget);
    await during(tester, container.read(sessionProvider.notifier).signOut());
    await settle(tester, const Duration(seconds: 1));

    await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
    await tapText(tester, 'Alerts', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.text('Sadia Islam cancelled “CPC Intra-University Hackathon 2026”'), findsOneWidget);
    await settle(tester, const Duration(seconds: 2));
  });
}
