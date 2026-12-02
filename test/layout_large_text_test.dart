import 'package:diu_pulse/features/notifications/notifications_binder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The notification explainer must fit (or scroll) on a 360 × 800 phone with
/// the phone's font size turned up — reported as "bottom overflowed by 37 px".
void main() {
  for (final scale in [1.0, 1.3, 1.6, 2.0]) {
    testWidgets('notification explainer fits at text scale $scale', (tester) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      bool? answer;
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async => answer = await showNotificationExplainer(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'no overflow at text scale $scale');
      expect(find.byType(NotificationExplainer), findsOneWidget);
      // Both buttons can be reached and pressed.
      await tester.scrollUntilVisible(find.text('Not now'), 100, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });
  }
}
