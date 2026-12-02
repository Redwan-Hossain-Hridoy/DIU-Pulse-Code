import 'dart:math' as math;

import 'package:diu_pulse/core/errors/app_exception.dart';
import 'package:diu_pulse/core/theme/app_theme.dart';
import 'package:diu_pulse/data/demo/demo_event_repository.dart';
import 'package:diu_pulse/data/demo/demo_store.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/features/events/event_form_checks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Unit checks for the 1.1 Phase 1 rules that need no screen.
void main() {
  final now = DateTime.utc(2026, 11, 18, 6);

  EventFormValues values({
    String? organizer = 'o',
    String? category = 'c',
    String title = 'A good title',
    String venue = '',
    String description = '',
    DateTime? start,
    DateTime? end,
    String video = '',
    String registration = '',
    bool live = false,
  }) =>
      EventFormValues(
        organizerId: organizer,
        categoryId: category,
        title: title,
        venue: venue,
        description: description,
        start: start,
        end: end,
        video: video,
        registration: registration,
        isLive: live,
      );

  group('CR-09.6 event form checks', () {
    test('Save draft requires only organizer, category, title and start date', () {
      final ok = checkEventForm(values(start: now.add(const Duration(days: 40))), publish: false, now: now);
      expect(ok, isEmpty, reason: 'no venue, no description and a far date are fine for a draft');

      final missing = checkEventForm(values(organizer: null, category: null, title: ''), publish: false, now: now);
      expect(missing.keys, [EventField.organizer, EventField.category, EventField.title, EventField.start]);
    });

    test('a draft still refuses what the database refuses for every row', () {
      final start = now.add(const Duration(days: 2));
      final p = checkEventForm(
        values(start: start, end: start.subtract(const Duration(hours: 1)), registration: 'not a link'),
        publish: false,
        now: now,
      );
      expect(p.keys, [EventField.end, EventField.registration]);
    });

    test('Publish 70 days ahead with a 10-character description marks both, in screen order', () {
      final p = checkEventForm(
        values(venue: 'Room 1001', description: 'Too short.', start: now.add(const Duration(days: 70))),
        publish: true,
        now: now,
      );
      expect(p.keys, [EventField.start, EventField.description]);
      expect(p[EventField.description], 'Add at least 20 characters (now 10)');
      // Phase 2 (CR-01.1.1): the limit is 60 days.
      expect(p[EventField.start], startsWith('The event can start at most 60 days from now (by '));
      expect(problemsSummary(p.keys), '2 things to fix: Start date · Description');
    });

    test('the date rule under the field is the one used for saving (CR-09.6.3)', () {
      final soon = now.add(const Duration(minutes: 30));
      expect(startWindowProblem(soon, now: now), 'The event must start at least 1 hour from now');
      final p = checkEventForm(values(venue: 'Lab', description: 'x' * 30, start: soon), publish: true, now: now);
      expect(p[EventField.start], startWindowProblem(soon, now: now));
    });

    test('a live event uses the publishing rules, the date window only when the dates changed', () {
      final past = now.subtract(const Duration(hours: 2));
      final unchanged = EventFormValues(
        organizerId: 'o',
        categoryId: 'c',
        title: 'Title here',
        venue: '',
        description: 'x' * 30,
        start: past,
        end: null,
        video: '',
        registration: '',
        isLive: true,
        datesChanged: false,
      );
      expect(checkEventForm(unchanged, publish: false, now: now).keys, [EventField.venue]);
    });

    test('server messages land on their field (CR-09.6.9)', () {
      expect(fieldForServerError('The event must start at least 1 hour from now.'), EventField.start);
      expect(fieldForServerError('The event can start at most 14 days from now.'), EventField.start);
      expect(fieldForServerError('The description needs at least 20 characters.'), EventField.description);
      expect(fieldForServerError('The registration link must start with https://'), EventField.registration);
      expect(fieldForServerError('An event can last at most 7 days.'), EventField.end);
      expect(fieldForServerError('Something else entirely.'), isNull);
      expect(problemsSummary([EventField.title]), '1 thing to fix: Title');
    });
  });

  group('CR-09.2.4 a failed photo keeps the event and is retried without a copy', () {
    test('demo repository reports the failed photo and the second save uploads it', () async {
      final store = DemoStore()..currentEmail = 'demo.admin@diu.edu.bd';
      final repo = DemoEventRepository(store);
      final org = store.organizers.firstWhere((o) => o.name == 'Computer and Programming Club');
      final cat = store.categories.first;
      final draft = EventDraft(
        organizerId: org.id,
        categoryId: cat.id,
        title: 'Photo retry test',
        venue: '',
        descriptionMd: '',
        startsAt: DateTime.now().toUtc().add(const Duration(days: 3)),
        photos: const [PhotoSlot.local('/tmp/a.jpg'), PhotoSlot.local('/tmp/b.jpg')],
      );
      final before = store.events.length;
      store.failPhotoUploads = 1;
      PhotoUploadFailure? failure;
      try {
        await repo.createDraft(draft);
      } on PhotoUploadFailure catch (f) {
        failure = f;
      }
      expect(failure, isNotNull);
      expect(failure!.failedPaths, ['/tmp/a.jpg']);
      expect(store.events.length, before + 1, reason: 'the draft is saved');
      final saved = store.events[failure.eventId]!;
      expect(saved.status, EventStatus.draft);
      expect(saved.photos, hasLength(1), reason: 'the photo that uploaded is kept');

      // Retry: the same draft is updated, no second event.
      final again = EventDraft(
        organizerId: org.id,
        categoryId: cat.id,
        title: draft.title,
        venue: '',
        descriptionMd: '',
        startsAt: draft.startsAt,
        photos: [PhotoSlot.existing(saved.photos.first), const PhotoSlot.local('/tmp/a.jpg')],
      );
      await repo.updateEvent(saved, again);
      expect(store.events.length, before + 1);
      expect(store.events[failure.eventId]!.photos, hasLength(2));
    });
  });

  group('CR-16 / CR-02 reference lists', () {
    test('demo lists: 57 clubs, 12 institutes, A–Z, Others last', () {
      final r = DemoStore().reference;
      expect(r.clubs, hasLength(57));
      expect(r.institutes, hasLength(12));
      List<String> names(List<dynamic> l) => [for (final x in l) (x.name as String)];
      final clubs = names(r.clubs);
      expect(clubs, [...clubs]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())));
      expect(r.categoriesAz.last.name, 'Others');
      expect(r.departmentsAz.first.name, 'Accounting');
      expect(r.departmentsAz.last.name, 'Tourism & Hospitality Management');
      for (final n in ['Green Earth Club', 'Industrial Innovation Club', 'Software Quality Assurance & Testing Club']) {
        expect(clubs, contains(n));
      }
      expect(names(r.institutes), contains('Psychological Services Center'));
    });
  });

  group('CR-24.5 themes', () {
    double lum(Color c) {
      double f(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
    }

    double contrast(Color a, Color b) {
      final x = lum(a), y = lum(b);
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    test('Light and Dark only; a saved Semi dark opens as Light (guide v2, D-1.1-10)', () {
      expect(ThemeChoice.values, [ThemeChoice.light, ThemeChoice.dark]);
      expect(ThemeChoice.fromName('semiDark'), ThemeChoice.light);
      expect(ThemeChoice.fromName('dark'), ThemeChoice.dark);
      expect(ThemeChoice.fromName(null), ThemeChoice.light);
      expect(AppPalette.light.isDark, isFalse);
      expect(AppPalette.dark.isDark, isTrue);
      // Guide 3: the page background is the three-colour gradient.
      expect(AppPalette.light.gradient,
          const [Color(0xFFD3EFDA), Color(0xFFF5F8F1), Color(0xFFD1E5F6)]);
    });

    test('text pairs reach 4.5:1 in both themes (guide v2, sections 3–4)', () {
      Color solid(Color c) => c.withValues(alpha: 1);
      for (final c in ThemeChoice.values) {
        final p = AppPalette.of(c);
        final primary = AppTheme.of(c).colorScheme.primary;
        for (final bg in {...p.gradient, solid(p.card), p.surface}) {
          expect(contrast(p.text, bg), greaterThanOrEqualTo(4.5), reason: '${c.label} text');
          expect(contrast(p.mutedText, bg), greaterThanOrEqualTo(4.5), reason: '${c.label} muted text');
          expect(contrast(primary, bg), greaterThanOrEqualTo(4.5), reason: '${c.label} brand text');
          expect(contrast(p.link, bg), greaterThanOrEqualTo(4.5), reason: '${c.label} links');
        }
        for (final t in [p.success, p.info, p.warning, p.danger, p.extra]) {
          expect(contrast(t.fg, t.bg), greaterThanOrEqualTo(4.5), reason: '${c.label} tint');
        }
        expect(contrast(p.placeholder, p.fieldFill), greaterThanOrEqualTo(4.5), reason: '${c.label} hints');
        // White labels on the tab bar and on the brand gradient.
        expect(contrast(Colors.white, p.tabBar.first), greaterThanOrEqualTo(4.5), reason: '${c.label} tab bar');
        expect(contrast(AppColors.leafDark, p.pillBackground), greaterThanOrEqualTo(4.5), reason: '${c.label} open tab');
      }
      expect(contrast(Colors.white, AppColors.brandStart), greaterThanOrEqualTo(4.3));
      expect(contrast(Colors.white, AppColors.ocean), greaterThanOrEqualTo(4.5));
      expect(contrast(AppColors.badgeText, AppColors.badge), greaterThanOrEqualTo(4.5));
    });
  });
}
