import 'package:diu_pulse/data/models/profile.dart';
import 'package:diu_pulse/features/super_admin/activity_log_screen.dart';
import 'package:diu_pulse/features/super_admin/organizer_detail_screen.dart';
import 'package:diu_pulse/features/super_admin/overview_screen.dart';
import 'package:diu_pulse/features/super_admin/staff_form_screen.dart';
import 'package:diu_pulse/features/super_admin/super_admins_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';

void main() {
  testWidgets('Overview shows stats; Organizers list; create a new admin', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
    expect(find.byType(OverviewScreen), findsOneWidget);
    expect(find.text('Registered users'), findsOneWidget);

    await tapText(tester, 'Organizers', last: true);
    await settle(tester, const Duration(seconds: 1));
    await tester.enterText(find.widgetWithText(TextField, 'Search clubs and institutes'), 'Computer and');
    await settle(tester);
    await tapText(tester, 'Computer and Programming Club');
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(OrganizerDetailScreen), findsOneWidget);
    expect(find.text('Tanvir Hasan'), findsOneWidget);

    // CR-22.2: two button-style options; the type comes first.
    await tapText(tester, 'Add Admin');
    expect(find.text('Promote existing User'), findsOneWidget);
    await tapText(tester, 'Create new Admin');
    expect(find.byType(StaffFormScreen), findsOneWidget);
    expect(find.text('Full name'), findsNothing, reason: 'no fields before the Admin type');
    await tester.tap(find.byType(DropdownButtonFormField<PersonType>));
    await settle(tester);
    await tapText(tester, 'Student', last: true);
    await enterField(tester, 'Full name', 'Md. Test Admin');
    await enterField(tester, 'DIU email', 'test.admin@diu.edu.bd');
    await enterField(tester, 'Mobile', '01799999999');
    await enterField(tester, 'Student ID', '0242310005109999');
    await tapText(tester, 'Choose the department');
    await tester.enterText(find.widgetWithText(TextField, 'Search…'), 'Computer Science');
    await settle(tester);
    await tester.tap(find.text('Computer Science & Engineering').last);
    await settle(tester);
    await enterField(tester, 'Password', 'admin12345');
    await enterField(tester, 'Confirm password', 'admin12345');
    await tapText(tester, 'Create account', last: true);
    await settle(tester, const Duration(seconds: 2));
    expect(find.byType(OrganizerDetailScreen), findsOneWidget);
    expect(find.text('Md. Test Admin'), findsOneWidget);
  });

  testWidgets('Settings → Super Admins and Activity Log', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
    await tapText(tester, 'Settings', last: true);
    await tester.scrollUntilVisible(find.text('Super Admins'), 300, scrollable: find.byType(Scrollable).last);
    await tapText(tester, 'Super Admins');
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(SuperAdminsScreen), findsOneWidget);
    expect(find.text('Add Super Admin'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Activity Log'), 300, scrollable: find.byType(Scrollable).last);
    await tapText(tester, 'Activity Log');
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(ActivityLogScreen), findsOneWidget);
  });
}
