import 'package:diu_pulse/app.dart';
import 'package:diu_pulse/features/tour/app_tour.dart';
import 'package:diu_pulse/state/app_state.dart';
import 'package:fleather/fleather.dart' show FleatherEditor;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Starts the whole app on demo data (no network, no plugins needed).
/// [firstRun]: the app tour and What's new behave as on a new phone;
/// otherwise both stay out of the way of the other tests (CR-19, CR-06.3).
Future<ProviderContainer> pumpDemoApp(
  WidgetTester tester, {
  bool firstRun = false,
  Map<String, Object> extraPrefs = const {},
  Size size = const Size(1080, 2340),
  double ratio = 2.75,
}) async {
  AppTour.autoStart = firstRun;
  SharedPreferences.setMockInitialValues({
    'data_mode': 'demo',
    if (!firstRun) 'whatsNew.seen': '1.0.0',
    ...extraPrefs,
  });
  PackageInfo.setMockInitialValues(
    appName: 'DIU Pulse',
    packageName: 'com.redwanhridoy.diupulse',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: '',
  );
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        dataModeProvider.overrideWithValue(DataMode.demo),
      ],
      child: const DiuPulseApp(),
    ),
  );
  // Gate splash shows for ~1.1 s.
  await settle(tester, const Duration(seconds: 2));
  final element = tester.element(find.byType(DiuPulseApp));
  return ProviderScope.containerOf(element);
}

/// Pumps frames for [d] (pumpAndSettle never ends with looping animations).
Future<void> settle(WidgetTester tester, [Duration d = const Duration(milliseconds: 900)]) async {
  final end = DateTime.now().add(const Duration(seconds: 1));
  var elapsed = Duration.zero;
  const step = Duration(milliseconds: 50);
  while (elapsed < d) {
    await tester.pump(step);
    elapsed += step;
  }
  if (DateTime.now().isBefore(end)) await tester.pump();
}

Future<void> tapText(WidgetTester tester, String text, {bool last = false}) async {
  var f = last ? find.text(text).last : find.text(text).first;
  // Built but below the screen (a long form): scroll it into view.
  if (find.text(text).evaluate().isEmpty) {
    final off = find.text(text, skipOffstage: false);
    // Not built yet (a lazy list, e.g. the Feed below its strips): scroll to it.
    if (off.evaluate().isEmpty && find.byType(Scrollable).evaluate().isNotEmpty) {
      try {
        await tester.scrollUntilVisible(find.text(text), 250, scrollable: find.byType(Scrollable).first, maxScrolls: 40);
      } on StateError {
        // Above the screen (the list was scrolled down): scroll back up.
        await tester.scrollUntilVisible(find.text(text), -250, scrollable: find.byType(Scrollable).first, maxScrolls: 40);
      }
    }
    f = find.text(text).evaluate().isEmpty
        ? (last ? off.last : off.first)
        : (last ? find.text(text).last : find.text(text).first);
  }
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await settle(tester);
}

Future<void> enterField(WidgetTester tester, String label, String value) async {
  // AppTextField shows its label above the TextFormField in the same Column.
  final labelFinder = find.text(label).first;
  final field = find.descendant(
    of: find.ancestor(of: labelFinder, matching: find.byType(Column)).first,
    matching: find.byType(TextFormField),
  );
  await tester.ensureVisible(field.first);
  await tester.enterText(field.first, value);
  await tester.pump();
}

/// Replaces the text of the open rich-text description editor (CR-09.5).
/// Fleather takes keyboard input as deltas, so tests change its document
/// through the controller, as typing would.
void typeInEditor(WidgetTester tester, String text, {bool append = false}) {
  final c = tester.widget<FleatherEditor>(find.byType(FleatherEditor)).controller;
  final len = c.document.length - 1;
  if (append) {
    c.replaceText(len, 0, text, selection: TextSelection.collapsed(offset: len + text.length));
  } else {
    c.replaceText(0, len, text, selection: TextSelection.collapsed(offset: text.length));
  }
}
