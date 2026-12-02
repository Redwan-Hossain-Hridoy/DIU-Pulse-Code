import 'package:diu_pulse/core/theme/app_theme.dart';
import 'package:diu_pulse/core/widgets/action_option.dart';
import 'package:diu_pulse/core/widgets/common.dart';
import 'package:diu_pulse/core/widgets/pill_tabs.dart';
import 'package:diu_pulse/core/widgets/search_picker.dart';
import 'package:diu_pulse/data/models/notification.dart';
import 'package:diu_pulse/features/notifications/frequency_cards.dart';
import 'package:diu_pulse/features/settings/settings_screen.dart';
import 'package:diu_pulse/features/super_admin/overview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';

/// CR-02.6.3, CR-24.6.2, CR-06.4: every new screen, sheet and dialog of
/// Phase 1 works at the largest phone font size (200 %) on a small phone
/// (360 × 640) in all three themes, and scrolls instead of overflowing.
/// Any overflow is reported by Flutter as an exception and fails the test.
void main() {
  Future<void> pumpAt(WidgetTester tester, Widget home, {ThemeChoice theme = ThemeChoice.light}) async {
    tester.view.physicalSize = const Size(720, 1280);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.of(theme),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
        child: child!,
      ),
      home: Scaffold(body: home),
    ));
    await tester.pump();
  }

  final organizers = [
    for (var i = 0; i < 57; i++)
      PickerOption(value: 'c$i', label: 'A rather long club name number $i', group: 'Clubs', count: i % 4, kind: 'Club'),
    for (var i = 0; i < 12; i++)
      PickerOption(value: 'i$i', label: 'Institute $i', group: 'Institutes', count: i % 2, kind: 'Institute'),
  ];

  for (final theme in ThemeChoice.values) {
    testWidgets('picker sheet, multi-select and ✕ field at 200 % (${theme.label})', (tester) async {
      String? value = 'c3';
      await pumpAt(
        tester,
        StatefulBuilder(
          builder: (context, set) => ListView(children: [
            SearchPickerField<String>(
              label: 'Organizer',
              hint: 'All organizers',
              noun: 'organizer',
              clearLabel: 'Clear organizer filter',
              options: organizers,
              value: value,
              onChanged: (v) => set(() => value = v),
            ),
            ElevatedButton(
              onPressed: () => showMultiPicker<String>(context,
                  title: 'Follow organizers', options: organizers, selected: {'c1', 'c2', 'i3'}, noun: 'organizer'),
              child: const Text('multi'),
            ),
          ]),
        ),
        theme: theme,
      );
      expect(find.byTooltip('Clear organizer filter'), findsOneWidget);
      await tester.tap(find.text('A rather long club name number 3'));
      await tester.pumpAndSettle();
      // CR-02.1.5: the selected organizer is shown, marked with a check.
      expect(find.byIcon(LucideIcons.circleCheck), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, 1500));
      await tester.pumpAndSettle();
      expect(find.text('Clubs (57)'), findsOneWidget);
      // The selected organizer's group is open and the list scrolls.
      await tester.drag(find.byType(ListView).last, const Offset(0, -2000));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.tap(find.text('multi'));
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsNWidgets(3));
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      expect(find.text('Clear all?'), findsOneWidget);
      await tester.tap(find.text('Clear all').last);
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('frequency cards, action sheet, pill tabs, stat cards and previews at 200 % (${theme.label})',
        (tester) async {
      var f = NotifFrequency.all;
      await pumpAt(
        tester,
        DefaultTabController(
          length: 3,
          child: StatefulBuilder(
            builder: (context, set) => ListView(children: [
              FrequencyCards(value: f, onChanged: (v) => set(() => f = v)),
              Builder(
                builder: (context) => PillTabBar(
                  controller: DefaultTabController.of(context),
                  tabs: const [PillTab('Clubs', count: 57), PillTab('Institutes', count: 12), PillTab('Categories', count: 20)],
                ),
              ),
              const IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: StatCard(icon: LucideIcons.calendarCheck, label: 'Upcoming events', value: 128)),
                  Expanded(child: StatCard(icon: LucideIcons.users, label: 'Registered users', value: 12345)),
                ]),
              ),
              for (final t in ThemeChoice.values) Row(children: [ThemePreview(choice: t), Text(t.label)]),
              ElevatedButton(
                onPressed: () => showActionSheet<void>(context, title: 'Computer and Programming Club', options: (s) => [
                  ActionOption(icon: LucideIcons.userPlus, title: 'Create new Admin', onTap: () {}),
                  ActionOption(icon: LucideIcons.circleArrowUp, title: 'Promote existing User', onTap: () {}),
                  ActionOption(icon: LucideIcons.trash2, title: 'Remove Admin role', destructive: true, onTap: () {}),
                ]),
                child: const Text('sheet'),
              ),
              ElevatedButton(
                onPressed: () => confirmDialog(context,
                    title: "Delete the category 'Competition'?",
                    message: "This category has 3 active events. They will move to 'Others'.",
                    confirmLabel: 'Delete',
                    destructive: true),
                child: const Text('dialog'),
              ),
            ]),
          ),
        ),
        theme: theme,
      );
      await tester.tap(find.text('Minimal'));
      await tester.pump();
      expect(f, NotifFrequency.minimal);

      await tester.scrollUntilVisible(find.text('sheet'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Promote existing User'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('dialog'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the whole app at 200 %: Feed filters, Organizers tabs, event form problems', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpDemoApp(tester, size: const Size(720, 1280), ratio: 2.0);
    await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
    await tapText(tester, 'Events', last: true);
    await settle(tester, const Duration(seconds: 1));
    await tapText(tester, 'All organizers');
    await tapText(tester, 'Clubs (57)');
    await tester.binding.handlePopRoute();
    await settle(tester);

    await tapText(tester, 'Organizers', last: true);
    await settle(tester, const Duration(seconds: 1));
    expect(find.text('57'), findsOneWidget);

    await tapText(tester, 'Events', last: true);
    await tapText(tester, 'Post Event');
    await tapText(tester, 'Publish', last: true);
    expect(find.textContaining('things to fix'), findsWidgets);
    await settle(tester, const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
