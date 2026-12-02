import 'package:diu_pulse/features/portal/portal_screen.dart';
import 'package:diu_pulse/features/settings/delete_account_screen.dart';
import 'package:diu_pulse/features/shell/shells.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';

Future<void> openDeleteAccount(WidgetTester tester) async {
  await tapText(tester, 'Settings', last: true);
  await tester.scrollUntilVisible(find.text('Delete account'), 300, scrollable: find.byType(Scrollable).last);
  await tapText(tester, 'Delete account');
  await settle(tester);
  expect(find.byType(DeleteAccountScreen), findsOneWidget);
}

void main() {
  testWidgets('R2.12: a User deletes the account by typing DELETE; signing in again fails', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
    expect(find.byType(UserShell), findsOneWidget);
    await openDeleteAccount(tester);

    final button = find.ancestor(of: find.text('Delete my account'), matching: find.bySubtype<FilledButton>());
    expect(tester.widget<FilledButton>(button).onPressed, isNull, reason: 'disabled until DELETE is typed');
    await tester.enterText(find.byType(TextField).last, 'delete');
    await settle(tester);
    expect(tester.widget<FilledButton>(button).onPressed, isNull, reason: 'must be exactly DELETE');
    await tester.enterText(find.byType(TextField).last, 'DELETE');
    await settle(tester);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await settle(tester);
    await tapText(tester, 'Delete for good', last: true);
    await settle(tester, const Duration(seconds: 2));

    expect(find.byType(PortalScreen), findsOneWidget);
    expect(find.text('Your account has been deleted.'), findsOneWidget);

    await signIn(tester, admin: false, email: 'demo.student2@s.diu.edu.bd');
    expect(find.byType(UserShell), findsNothing);
    expect(find.text('Incorrect email or password.'), findsOneWidget);
  });

  testWidgets('The Original Super Admin must transfer the status first', (tester) async {
    await pumpDemoApp(tester);
    await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
    await openDeleteAccount(tester);
    expect(find.text('Transfer the Original status first'), findsOneWidget);
    expect(find.text('Delete my account'), findsNothing);
  });
}
