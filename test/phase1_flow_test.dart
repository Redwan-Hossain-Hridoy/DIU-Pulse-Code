import 'package:diu_pulse/app.dart' show AppRoot;
import 'package:diu_pulse/core/widgets/common.dart';
import 'package:diu_pulse/core/widgets/ds.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/features/events/event_form_screen.dart';
import 'package:diu_pulse/features/notifications/alerts_screen.dart';
import 'package:diu_pulse/state/notifications_state.dart';
import 'package:diu_pulse/state/providers.dart';
import 'package:diu_pulse/state/session.dart';
import 'package:diu_pulse/state/session_hooks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'events_flow_test.dart' show signIn;
import 'helpers.dart';

/// Opens [screen] on top of whatever the signed-in shell shows.
Future<void> push(WidgetTester tester, Widget screen) async {
  final nav = Navigator.of(tester.element(find.byType(AppRoot)));
  nav.push(MaterialPageRoute(builder: (_) => screen));
  await settle(tester, const Duration(seconds: 1));
}

/// Awaits [f] while pumping frames (demo latency uses timers).
Future<T> during<T>(WidgetTester tester, Future<T> f) async {
  await settle(tester, const Duration(seconds: 1));
  return f;
}

Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settle(tester);
}

void main() {
  group('CR-02 filters', () {
    testWidgets('grouped organizer list: collapsed groups, one open at a time, search, ✕ clears', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');

      await tapText(tester, 'All organizers');
      expect(find.text('Clubs (57)'), findsOneWidget);
      expect(find.text('Institutes (12)'), findsOneWidget);
      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.text('Computer and Programming Club')), findsNothing,
          reason: 'groups start collapsed');
      expect(find.descendant(of: sheet, matching: find.text('All organizers')), findsNothing,
          reason: 'no "All organizers" button in the sheet');

      await tapText(tester, 'Institutes (12)');
      expect(find.text('Career Development Center'), findsOneWidget);
      await tapText(tester, 'Clubs (57)');
      expect(find.text('Career Development Center'), findsNothing, reason: 'one group at a time');

      await tester.enterText(find.widgetWithText(TextField, 'Search…'), 'industrial');
      await settle(tester);
      expect(find.text('Clubs (1)'), findsOneWidget);
      expect(find.text('Institutes (1)'), findsOneWidget);
      expect(find.text('Industrial Innovation Club'), findsOneWidget);
      expect(find.text('Industrial Innovation Centre'), findsOneWidget);
      expect(find.text('Club'), findsOneWidget, reason: 'the type is shown in search results');
      expect(find.text('Institute'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Search…'), 'zzz');
      await settle(tester);
      expect(find.text('No organizer matches ‘zzz’.'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Search…'), 'computer and');
      await settle(tester);
      await tester.tap(find.text('Computer and Programming Club').last);
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('Computer and Programming Club'), findsWidgets);
      expect(find.byTooltip('Clear organizer filter', skipOffstage: false), findsOneWidget);
      expect(find.text('Clear filters', skipOffstage: false), findsOneWidget);

      await tester.ensureVisible(find.byTooltip('Clear organizer filter', skipOffstage: false));
      await settle(tester);
      await tester.tap(find.byTooltip('Clear organizer filter'));
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('All organizers', skipOffstage: false), findsOneWidget);
      expect(find.byTooltip('Clear organizer filter'), findsNothing);
      expect(find.text('Clubs (57)'), findsNothing, reason: '✕ never opens the list');
    });

    testWidgets('no results: "No events match these filters" with Clear filters', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await tester.enterText(find.widgetWithText(TextField, 'Search events, venues or organizers'), 'zzzzqq');
      await settle(tester, const Duration(seconds: 2));
      expect(find.text('No events match these filters'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Clear filters'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Clear filters'));
      await settle(tester, const Duration(seconds: 2));
      expect(find.text('No events match these filters'), findsNothing);
      expect(find.text('Clear filters'), findsNothing);
    });
  });

  group('CR-22 Organizers tab', () {
    testWidgets('pill tabs with counts; category delete says how many events move to Others', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
      await tapText(tester, 'Organizers', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(find.text('57'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.byType(TabBar), findsOneWidget);
      final bar = tester.widget<TabBar>(find.byType(TabBar));
      expect(bar.isScrollable, isFalse);
      expect(bar.dividerColor, Colors.transparent);

      // Swiping the content changes the tab.
      final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
      await tester.drag(find.byType(TabBarView), const Offset(-250, 0));
      await settle(tester, const Duration(seconds: 1));
      expect(tabs.index, 1);
      await tester.drag(find.byType(TabBarView), const Offset(-250, 0));
      await settle(tester, const Duration(seconds: 1));
      expect(tabs.index, 2);

      await tester.scrollUntilVisible(find.text('Competition'), 300, scrollable: find.byType(Scrollable).last);
      final row = find.ancestor(of: find.text('Competition'), matching: find.byType(ListRowTile));
      await tester.tap(find.descendant(of: row, matching: find.byTooltip('Delete category')));
      await settle(tester, const Duration(seconds: 1));
      expect(find.text("Delete the category 'Competition'?"), findsOneWidget);
      expect(find.textContaining("active events. They will move to 'Others'."), findsOneWidget);
      await tapText(tester, 'Cancel');

      await tester.scrollUntilVisible(find.text('Others'), 300, scrollable: find.byType(Scrollable).last);
      final others = find.ancestor(of: find.text('Others'), matching: find.byType(ListRowTile));
      expect(find.descendant(of: others, matching: find.byTooltip('Delete category')), findsNothing);
    });

    testWidgets('Add category: Back or Cancel 20 times never shows an error (CR-22.5)', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.super@diu.edu.bd');
      await tapText(tester, 'Organizers', last: true);
      await settle(tester, const Duration(seconds: 1));
      await tapText(tester, 'Categories');
      for (var i = 0; i < 20; i++) {
        await tester.tap(find.text('Add category'));
        await settle(tester, const Duration(milliseconds: 400));
        expect(find.byType(TextPromptDialog), findsOneWidget);
        if (i.isEven) {
          await back(tester);
        } else {
          await tester.tap(find.text('Cancel'));
          await settle(tester, const Duration(milliseconds: 400));
        }
        expect(tester.takeException(), isNull, reason: 'round $i');
        expect(find.byType(TextPromptDialog), findsNothing);
      }
      expect(find.byType(ErrorWidget), findsNothing);
    });
  });

  group('CR-09 event form', () {
    testWidgets('Edit loads the complete event, not the card (CR-09.1.1)', (tester) async {
      final container = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final full = (await during(tester, container.read(eventRepositoryProvider).getEvent('ev-0')))!;
      expect(full.descriptionMd.length, greaterThan(20));
      // A card from a list has no description.
      final card = EventItem.fromJson({...full.toJson(), 'description_md': ''});
      await push(tester, EventFormScreen(existing: card));
      // Phase 2: the description is a formatted preview card (CR-09.5.1).
      expect(find.textContaining('Build something amazing in 8 hours!', findRichText: true, skipOffstage: false),
          findsOneWidget);
      expect(find.text('Edit event'), findsOneWidget);
    });

    testWidgets('a missing event shows Retry, never an empty form (CR-09.1.2)', (tester) async {
      final container = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final full = (await during(tester, container.read(eventRepositoryProvider).getEvent('ev-0')))!;
      final gone = EventItem.fromJson({...full.toJson(), 'id': 'ev-missing'});
      await push(tester, EventFormScreen(existing: gone));
      expect(find.text("Couldn't load the event"), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Title'), findsNothing);
      for (final label in ['Save draft', 'Publish']) {
        final button = find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());
        expect(tester.widget<ButtonStyleButton>(button.first).onPressed, isNull, reason: '$label is disabled');
      }
    });

    testWidgets('Back with changes asks "Discard your changes?" (CR-09.1.3)', (tester) async {
      await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      await push(tester, const EventFormScreen());
      await enterField(tester, 'Title', 'Something typed');
      await back(tester);
      expect(find.text('Discard your changes?'), findsOneWidget);
      await tapText(tester, 'Keep editing');
      expect(find.byType(EventFormScreen), findsOneWidget);
      await back(tester);
      await tapText(tester, 'Discard', last: true);
      expect(find.byType(EventFormScreen), findsNothing);
    });

    testWidgets('unsaved copy is offered again; marks, top box and jump (CR-09.1.4, CR-09.6)', (tester) async {
      final container = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final tech = container.read(referenceDataProvider).value!.categories.firstWhere((c) => c.name == 'Tech');
      await during(tester, container.read(localCacheProvider).writeJson('eventForm.new', {
        'category': tech.id,
        'title': 'Restored hackathon',
        'venue': 'Lab 9',
        'description': 'Too short.',
        'start': DateTime.now().toUtc().add(const Duration(days: 70)).toIso8601String(),
      }));
      await push(tester, const EventFormScreen());
      expect(find.text('Restore your unsaved changes?'), findsOneWidget);
      await tapText(tester, 'Restore', last: true);
      expect(find.text('Restored hackathon'), findsOneWidget);

      await tapText(tester, 'Publish', last: true);
      expect(find.text('2 things to fix — see the marked fields'), findsOneWidget);
      // The form scrolled to the first problem, the start date.
      expect(find.textContaining('The event can start at most 60 days from now (by'), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
      await settle(tester);
      expect(find.text('2 things to fix: Start date · Description'), findsOneWidget);
      expect(find.byType(EventFormScreen), findsOneWidget, reason: 'the form never closes on a problem');

      // Tapping an item jumps to the field; the marks update while typing.
      await tester.tap(find.widgetWithText(TextButton, 'Description'));
      await settle(tester);
      expect(find.text('Add at least 20 characters (now 10)'), findsOneWidget);
      // Phase 2: the full-screen editor (CR-09.5.2).
      await tapText(tester, 'Edit description');
      typeInEditor(tester, 'Long enough description for the event now.');
      await settle(tester);
      await tapText(tester, 'Done');
      expect(find.text('Add at least 20 characters (now 10)'), findsNothing);
      await tester.drag(find.byType(ListView).first, const Offset(0, 3000));
      await settle(tester);
      expect(find.text('1 thing to fix: Start date'), findsOneWidget);
    });

    testWidgets('Save draft needs only organizer, category, title and start date (CR-09.6.2)', (tester) async {
      final container = await pumpDemoApp(tester);
      await signIn(tester, admin: true, email: 'demo.admin@diu.edu.bd');
      final tech = container.read(referenceDataProvider).value!.categories.firstWhere((c) => c.name == 'Tech');
      await during(tester, container.read(localCacheProvider).writeJson('eventForm.new', {
        'category': tech.id,
        'title': 'Draft with little',
        'start': DateTime.now().toUtc().add(const Duration(days: 40)).toIso8601String(),
      }));
      await push(tester, const EventFormScreen());
      await tapText(tester, 'Restore', last: true);
      await tapText(tester, 'Save draft', last: true);
      await settle(tester, const Duration(seconds: 2));
      expect(find.byType(EventFormScreen), findsNothing);
      final mine = await during(
        tester,
        container.read(eventRepositoryProvider).organizerEvents(container.read(currentProfileProvider)!.organizerId!),
      );
      expect(mine.where((e) => e.title == 'Draft with little' && e.isDraft), hasLength(1));
      expect(container.read(localCacheProvider).readJson('eventForm.new'), isNull, reason: 'copy dropped');
    });
  });

  group('CR-18 Alerts', () {
    testWidgets('swipe to delete with Undo; Clear all asks first', (tester) async {
      final container = await pumpDemoApp(tester);
      await signIn(tester, admin: false, email: 'demo.student@diu.edu.bd');
      await tapText(tester, 'Alerts', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(find.byType(AlertsScreen), findsOneWidget);
      final count = container.read(inboxProvider).value!.items.length;
      expect(count, greaterThan(1));

      await tester.drag(find.byType(AlertTile).first, const Offset(-600, 0));
      await settle(tester, const Duration(seconds: 1));
      expect(container.read(inboxProvider).value!.items.length, count - 1);
      await tester.tap(find.text('Undo'));
      await settle(tester, const Duration(seconds: 2));
      expect(container.read(inboxProvider).value!.items.length, count);

      await tester.tap(find.byTooltip('More options'));
      await settle(tester);
      await tapText(tester, 'Clear all');
      expect(find.text('Clear all alerts?'), findsOneWidget);
      await tapText(tester, 'Clear all', last: true);
      await settle(tester, const Duration(seconds: 1));
      expect(container.read(inboxProvider).value!.items, isEmpty);
    });
  });
}
