import 'package:diu_pulse/data/demo/demo_store.dart';
import 'package:diu_pulse/features/auth/complete_profile_screen.dart';
import 'package:diu_pulse/features/portal/portal_screen.dart';
import 'package:diu_pulse/features/shell/shells.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  testWidgets('User Portal sign-in opens the User shell immediately, sign-out returns to the portal',
      (tester) async {
    await pumpDemoApp(tester);
    expect(find.byType(PortalScreen), findsOneWidget);

    await tapText(tester, 'User Portal');
    await enterField(tester, 'Email', 'demo.student@diu.edu.bd');
    await enterField(tester, 'Password', DemoStore.demoPassword);
    await tapText(tester, 'Sign in', last: true);
    await settle(tester, const Duration(seconds: 2));

    // R2.7: no Back press needed.
    expect(find.byType(UserShell), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);

    await tapText(tester, 'Settings', last: true);
    // Profile card and the editable Name row (CR-12.5.2).
    expect(find.text('Ayesha Rahman'), findsWidgets);

    await tester.scrollUntilVisible(find.text('Sign out'), 300, scrollable: find.byType(Scrollable).last);
    await tapText(tester, 'Sign out');
    await tapText(tester, 'Sign out', last: true); // confirm dialog
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(PortalScreen), findsOneWidget);
  });

  testWidgets('A User account is refused at the Admin Portal', (tester) async {
    await pumpDemoApp(tester);
    await tapText(tester, 'Admin Portal');
    await enterField(tester, 'Email', 'demo.student@diu.edu.bd');
    await enterField(tester, 'Password', DemoStore.demoPassword);
    await tapText(tester, 'Sign in', last: true);
    await settle(tester, const Duration(seconds: 2));
    // CR-14.4.3
    expect(find.text("This account isn't an Admin. Use the User Portal."), findsOneWidget);
    expect(find.byType(UserShell), findsNothing);
  });

  testWidgets('Admin Portal opens the Super Admin shell from the role', (tester) async {
    await pumpDemoApp(tester);
    await tapText(tester, 'Admin Portal');
    await enterField(tester, 'Email', 'demo.super@diu.edu.bd');
    await enterField(tester, 'Password', DemoStore.demoPassword);
    await tapText(tester, 'Sign in', last: true);
    await settle(tester, const Duration(seconds: 2));
    expect(find.byType(SuperShell), findsOneWidget);
  });

  testWidgets('Registration: email → code → details → Feed', (tester) async {
    await pumpDemoApp(tester);
    await tapText(tester, 'User Portal');
    await tapText(tester, 'Create account');
    await enterField(tester, 'Official DIU email', 'new.student@s.diu.edu.bd');
    await tapText(tester, 'Send code', last: true);
    await settle(tester, const Duration(seconds: 1));

    await tester.enterText(find.byType(TextField).first, DemoStore.demoCode);
    await settle(tester, const Duration(seconds: 2));
    expect(find.byType(CompleteProfileScreen), findsOneWidget);

    // CR-12.1: a User gives only a name and a password.
    expect(find.text('Student ID'), findsNothing);
    expect(find.text('Mobile number'), findsNothing);
    await enterField(tester, 'Your name', 'Test Student');
    await enterField(tester, 'Password', 'abcd1234');
    await enterField(tester, 'Confirm password', 'abcd1234');

    // "Create account" stays disabled until the box is ticked (R2.4).
    final button = find.widgetWithText(ElevatedButton, 'Create account');
    await tester.ensureVisible(button);
    expect(tester.widget<ElevatedButton>(button).onPressed, isNull);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(tester.widget<ElevatedButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await settle(tester, const Duration(seconds: 2));
    expect(find.byType(UserShell), findsOneWidget);
  });
}
