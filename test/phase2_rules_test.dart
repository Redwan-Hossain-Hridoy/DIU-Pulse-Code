import 'package:diu_pulse/core/rich/parchment_bridge.dart';
import 'package:diu_pulse/core/rich/rich_doc.dart';
import 'package:diu_pulse/core/services/calendar_service.dart';
import 'package:diu_pulse/core/services/photo_saver.dart';
import 'package:diu_pulse/core/utils/video_platforms.dart';
import 'package:diu_pulse/data/models/admin.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/data/models/organizer_page.dart';
import 'package:diu_pulse/data/models/profile.dart';
import 'package:diu_pulse/data/models/reference.dart';
import 'package:diu_pulse/features/events/event_form_checks.dart';
import 'package:diu_pulse/features/events/widgets/event_schedule.dart';
import 'package:diu_pulse/features/staff/staff_directory_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Phase 2 rules that need no screen (B17.3.1: acceptance checks as tests).
void main() {
  final now = DateTime.utc(2026, 11, 19, 6);

  EventFormValues values({
    DateTime? start,
    DateTime? opens,
    DateTime? closes,
    CardDateMode mode = CardDateMode.event,
    String cardText = '',
    String registration = '',
    String video = '',
    List<dynamic>? doc,
    int maxLead = 60,
  }) =>
      EventFormValues(
        organizerId: 'o',
        categoryId: 'c',
        title: 'Programming Olympiad',
        venue: 'Auditorium',
        descriptionDoc: doc ?? RichDoc.fromPlain('A long enough description of the event.'),
        start: start ?? now.add(const Duration(days: 10)),
        end: null,
        video: video,
        registration: registration,
        registrationOpens: opens,
        registrationCloses: closes,
        cardDateMode: mode,
        cardDateText: cardText,
        maxLeadDays: maxLead,
      );

  group('CR-01 dates, registration period and card date', () {
    test('59 days ahead publishes; 61 days is refused with the CR-01.1.7 message (check 1)', () {
      expect(checkEventForm(values(start: now.add(const Duration(days: 59))), publish: true, now: now), isEmpty);
      final p = checkEventForm(values(start: now.add(const Duration(days: 61))), publish: true, now: now);
      expect(p[EventField.start], startsWith('The event can start at most 60 days from now (by '));
    });

    test('a lower max_lead_days is used (CR-01.1.3)', () {
      final p = checkEventForm(values(start: now.add(const Duration(days: 40)), maxLead: 30), publish: true, now: now);
      expect(p[EventField.start], startsWith('The event can start at most 30 days from now'));
    });

    test('registration rules and messages (CR-01.2.2, check 3)', () {
      final start = now.add(const Duration(days: 10));
      expect(checkEventForm(values(opens: now), publish: false, now: now)[EventField.registrationCloses],
          'Choose when registration closes.');
      expect(
          checkEventForm(values(opens: now.add(const Duration(days: 3)), closes: now.add(const Duration(days: 2))),
              publish: false, now: now)[EventField.registrationOpens],
          'Registration must open before it closes.');
      expect(
          checkEventForm(values(start: start, closes: start.add(const Duration(hours: 1))), publish: false, now: now)[
              EventField.registrationCloses],
          'Registration must close before the event starts.');
      expect(checkEventForm(values(closes: now.add(const Duration(days: 2))), publish: true, now: now), isEmpty);
    });

    test('card date: deadline needs "closes"; own text 3–40 characters (CR-01.5.1)', () {
      expect(checkEventForm(values(mode: CardDateMode.registrationDeadline), publish: false, now: now).keys,
          [EventField.cardDate]);
      expect(checkEventForm(values(mode: CardDateMode.custom, cardText: 'ab'), publish: false, now: now)[EventField.cardDate],
          'Add at least 3 characters (now 2)');
      expect(checkEventForm(values(mode: CardDateMode.custom, cardText: 'Round 1: 20 Nov · Final: 5 Dec'),
          publish: false, now: now), isEmpty);
    });

    test('an event without a registration link is fine (check 9)', () {
      expect(checkEventForm(values(registration: ''), publish: true, now: now), isEmpty);
      expect(checkEventForm(values(registration: 'forms.gle/abc'), publish: true, now: now), isEmpty);
    });

    EventItem item({DateTime? opens, DateTime? closes, EventStatus status = EventStatus.published,
            CardDateMode mode = CardDateMode.event, String? text, String? link = 'https://forms.gle/x'}) =>
        EventItem(
          id: 'e',
          organizerId: 'o',
          organizerName: 'CPC',
          organizerType: OrganizerType.club,
          categoryId: 'c',
          categoryName: 'Competition',
          title: 'Olympiad',
          venue: 'Hall',
          descriptionMd: '',
          startsAt: now.add(const Duration(days: 40)),
          status: status,
          registrationUrl: link,
          registrationOpensAt: opens,
          registrationClosesAt: closes,
          cardDateMode: mode,
          cardDateText: text,
        );

    test('registration state, card line and Register button (CR-01.2.4, CR-01.2.5, check 4)', () {
      final soon = item(opens: now.add(const Duration(days: 3)), closes: now.add(const Duration(days: 20)));
      expect(soon.registrationState(now), RegistrationState.opensSoon);
      expect(EventSchedule.cardRegistration(soon, now: now), startsWith('Registration opens '));
      expect(EventSchedule.registerNote(soon, now: now), startsWith('Opens '));

      final open = item(opens: now.subtract(const Duration(days: 1)), closes: now.add(const Duration(days: 5)));
      expect(open.registrationState(now), RegistrationState.open);
      expect(EventSchedule.cardRegistration(open, now: now), startsWith('Registration open · closes '));
      expect(EventSchedule.registerNote(open, now: now), 'closes in 5 days');

      final closed = item(closes: now.subtract(const Duration(hours: 1)));
      expect(closed.registrationState(now), RegistrationState.closed);
      expect(EventSchedule.cardRegistration(closed, now: now), 'Registration closed');

      final cancelled = item(closes: now.add(const Duration(days: 2)), status: EventStatus.cancelled);
      expect(cancelled.registrationState(now), RegistrationState.none);
      expect(cancelled.showsRegister, isFalse);
      expect(item(link: null).showsRegister, isFalse);
    });

    test('the deadline label falls back to the event date after the deadline (check 7)', () {
      final before = item(closes: now.add(const Duration(days: 2)), mode: CardDateMode.registrationDeadline);
      expect(EventSchedule.cardDate(before, now: now).$2, startsWith('Registration deadline: '));
      final after = item(closes: now.subtract(const Duration(days: 1)), mode: CardDateMode.registrationDeadline);
      expect(EventSchedule.cardDate(after, now: now).$2, isNot(contains('Registration')));
      final own = item(mode: CardDateMode.custom, text: 'Every Friday this month');
      expect(EventSchedule.cardDate(own, now: now), (LucideIcons.calendar, 'Every Friday this month'));
    });

    test('the saved row carries the registration period and card date', () {
      final d = EventDraft(
        organizerId: 'o',
        categoryId: 'c',
        title: 'T',
        venue: 'V',
        descriptionDoc: RichDoc.fromPlain('x'),
        startsAt: now,
        registrationOpensAt: now,
        registrationClosesAt: now,
        cardDateMode: CardDateMode.custom,
        cardDateText: ' Round 1 ',
      );
      final row = d.toRow();
      expect(row['card_date_mode'], 'custom');
      expect(row['card_date_text'], 'Round 1');
      expect(row['registration_opens_at'], isNotNull);
      expect(row.containsKey('description_md'), isFalse, reason: 'the document replaces the Markdown text');
      expect(row.containsKey('video_platform'), isTrue, reason: 'an empty video link clears its details');
    });
  });

  group('CR-09.5 rich-text description', () {
    test('old Markdown descriptions are converted (CR-09.5.10)', () {
      final ops = RichDoc.fromMarkdown('# Big\n**bold** and *it* ==hl== [form](forms.gle/x)\n- one\n1. first');
      expect(RichDoc.problem(ops), isNull, reason: 'the converted document passes the server rules');
      final lines = RichDoc.lines(ops);
      expect(lines[0].header, 1);
      expect(lines[1].pieces.firstWhere((p) => p.text == 'bold').bold, isTrue);
      expect(lines[1].pieces.firstWhere((p) => p.text == 'it').italic, isTrue);
      expect(lines[1].pieces.firstWhere((p) => p.text == 'hl').background?.hex, '#FFF176');
      expect(lines[1].pieces.firstWhere((p) => p.text == 'form').link, 'https://forms.gle/x');
      expect(lines[2].list, 'bullet');
      expect(lines[3].list, 'ordered');
    });

    test('only the toolbar formatting is allowed (CR-09.5.14)', () {
      expect(RichDoc.problem([
        {'insert': 'x', 'attributes': {'color': '#123456'}},
        {'insert': '\n'},
      ]), 'color');
      expect(RichDoc.problem([
        {'insert': 'x', 'attributes': {'link': 'javascript:alert(1)'}},
        {'insert': '\n'},
      ]), 'link');
      expect(RichDoc.problem([
        {'insert': 'x', 'attributes': {'font': 'Comic'}},
        {'insert': '\n'},
      ]), 'attribute font');
      expect(RichDoc.problem([{'insert': 'no end'}]), 'end');
    });

    test('the counter counts what students see; an emoji is one character (CR-09.5.8)', () {
      final ops = [
        {'insert': '🎉 Hi '},
        {'insert': 'link text', 'attributes': {'link': 'https://diu.edu.bd'}},
        {'insert': '\n\n'},
      ];
      expect(RichDoc.plainText(ops), '🎉 Hi link text');
      expect(RichDoc.visibleLength(ops), 14);
    });

    test('justify is applied only to paragraphs (CR-09.5.13)', () {
      final lines = RichDoc.lines([
        {'insert': 'Title'},
        {'insert': '\n', 'attributes': {'header': 2, 'align': 'justify'}},
        {'insert': 'Text'},
        {'insert': '\n', 'attributes': {'align': 'justify'}},
      ]);
      expect(lines[0].align, isNull);
      expect(lines[1].align, 'justify');
    });

    test('editor document ↔ stored document keeps formatting; colours follow the theme (CR-09.5.12)', () {
      final stored = [
        {'insert': 'Red', 'attributes': {'color': '#C62828', 'bold': true}},
        {'insert': ' and '},
        {'insert': 'yellow', 'attributes': {'background': '#FFF176'}},
        {'insert': '\n', 'attributes': {'align': 'center'}},
        {'insert': 'Point'},
        {'insert': '\n', 'attributes': {'list': 'bullet'}},
      ];
      final dark = ParchmentBridge.toParchment(stored, dark: true);
      final fgDark = dark.toDelta().toList().first.attributes!['fg'];
      expect(fgDark, RichPalette.textByHex('#C62828')!.dark);
      final back = ParchmentBridge.fromParchment(dark);
      expect(back, RichDoc.normalize(stored));
    });

    test('pasted text keeps lines and lists, and addresses become clean links (CR-09.5.6)', () {
      final d = ParchmentBridge.pasteDelta('Join us!\n- Register at cutt.ly/abc?fbclid=1\n• Bring a pen');
      final ops = d.toList();
      expect(ops.any((o) => o.attributes?['a'] == 'https://cutt.ly/abc'), isTrue);
      expect(ops.where((o) => o.attributes?['block'] == 'ul').length, 2);
    });
  });

  group('CR-10 video links', () {
    test('the 12 link forms of check 1 are recognised', () {
      final cases = {
        'https://youtu.be/dQw4w9WgXcQ': ('YouTube', 'video'),
        'https://youtube.com/shorts/dQw4w9WgXcQ': ('YouTube', 'short'),
        'https://m.youtube.com/watch?v=dQw4w9WgXcQ': ('YouTube', 'video'),
        'https://facebook.com/share/v/abc/': ('Facebook', 'video'),
        'https://fb.watch/abc/': ('Facebook', 'video'),
        'https://facebook.com/reel/123': ('Facebook', 'reel'),
        'https://instagram.com/reel/Cabc/': ('Instagram', 'reel'),
        'https://vt.tiktok.com/ZSabc/': ('TikTok', 'short'),
        'https://vimeo.com/123456789': ('Vimeo', 'video'),
        'https://drive.google.com/file/d/1AbC/view': ('Google Drive', 'file'),
        'https://example.com/clip.mp4': ('Video file', 'file'),
        'https://example.com/page': ('Website', 'page'),
      };
      cases.forEach((url, want) {
        final t = VideoPlatforms.detect(url);
        expect((t.platform, t.kind), want, reason: url);
      });
    });

    test('a Facebook post link is a post with the note (check 2)', () {
      final t = VideoPlatforms.detect('https://www.facebook.com/share/p/1HbNcRDQeG/');
      expect(t.label, 'Facebook · Post');
      expect(t.postLink, isTrue);
      expect(VideoPlatforms.embedUrl('https://www.facebook.com/share/p/1HbNcRDQeG/', t), isNull,
          reason: 'a post opens outside the app at its exact address');
    });

    test('YouTube plays in privacy-enhanced mode (CR-10.5.1)', () {
      const url = 'https://youtu.be/dQw4w9WgXcQ';
      expect(VideoPlatforms.embedUrl(url, VideoPlatforms.detect(url)), startsWith('https://www.youtube-nocookie.com/embed/'));
    });

    test('existing YouTube events keep their picture; others show the standard card (CR-10.6.5)', () {
      final e = EventItem.fromJson({
        'id': 'e', 'organizer_id': 'o', 'organizer_name': 'O', 'organizer_type': 'club', 'category_id': 'c',
        'category_name': 'C', 'title': 'T', 'venue': 'V', 'starts_at': now.toIso8601String(), 'status': 'published',
        'video_url': 'https://youtu.be/dQw4w9WgXcQ',
      });
      expect(e.videoPicture, 'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg');
      expect(e.cardImage, e.videoPicture, reason: 'without photos the video picture is the card picture (CR-10.4.2)');
      final fb = EventItem.fromJson({...e.toJson(), 'video_url': 'https://facebook.com/x/videos/1'});
      expect(fb.videoPicture, isNull);
    });
  });

  group('Settings, storage and helpers', () {
    test('App settings limits stay in their ranges', () {
      final l = AppLimits.fromConfig({'max_lead_days': 30, 'max_photos': 9, 'max_photo_mb': '12', 'support_reply_text': 'Soon.'});
      expect(l.maxLeadDays, 30);
      expect(l.maxPhotos, 5, reason: 'out of range: the default');
      expect(l.maxPhotoMb, 12);
      expect(l.supportReplyText, 'Soon.');
      expect(AppLimits.fromConfig({}).supportReplyText, 'We reply within 48 hours.');
    });

    test('"Photo storage: 640 MB of 1 GB"; a warning above 80 % (CR-08.4.4)', () {
      const use = StorageUse(usedBytes: 640 * 1024 * 1024, quotaMb: 1024);
      expect(use.label, 'Photo storage: 640 MB of 1 GB');
      expect(use.warning, isFalse);
      expect(const StorageUse(usedBytes: 900 * 1024 * 1024, quotaMb: 1024).warning, isTrue);
    });

    test('downloaded photo name "<event title>_<number>.jpg" (CR-08.5.4)', () {
      expect(PhotoSaver.fileName('CPC: Hackathon / 2026', 3), 'CPC Hackathon 2026_3');
    });

    test('Add to calendar: end is start + 2 hours without an end (CR-03.1.9)', () {
      final e = EventItem.fromJson({
        'id': 'e', 'organizer_id': 'o', 'organizer_name': 'CPC', 'organizer_type': 'club', 'category_id': 'c',
        'category_name': 'C', 'title': 'T', 'venue': 'Hall 1', 'starts_at': now.toIso8601String(), 'status': 'published',
      });
      final entry = CalendarService.entryFor(e);
      expect(entry['end'], now.add(const Duration(hours: 2)).millisecondsSinceEpoch);
      expect(entry['location'], 'Hall 1');
      expect(entry['notes'], contains('CPC'));
    });

    test('organizer page links get their icon from the address (CR-03.5.2)', () {
      expect(OrganizerLink.iconFor('https://chat.whatsapp.com/abc'), LucideIcons.messagesSquare);
      expect(OrganizerLink.iconFor('https://t.me/diucpc'), LucideIcons.send);
      expect(OrganizerLink.iconFor('https://facebook.com/diucpc'), LucideIcons.link);
      expect(OrganizerLink.iconFor('https://m.me/diucpc'), LucideIcons.messageCircle);
      expect(OrganizerLink.iconFor('https://diu.edu.bd'), LucideIcons.globe);
      expect(const OrganizerPage(id: 'x', name: 'Computer and Programming Club', type: OrganizerType.club).initials,
          'CPC');
    });

    test('the staff directory is a PDF with the confidentiality footer (CR-23)', () async {
      final bytes = await StaffDirectoryPdf.build([
        const DirectoryRow(kind: 'super_admin', name: 'A', email: 'a@diu.edu.bd', isOriginal: true),
        const DirectoryRow(kind: 'admin', organizerName: 'CPC', organizerType: OrganizerType.club, name: 'B'),
        const DirectoryRow(kind: 'no_admin', organizerName: 'Chess Club', organizerType: OrganizerType.club),
      ], createdBy: 'Tester');
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(StaffDirectoryPdf.footer, startsWith('Confidential — contains personal data.'));
    });
  });
}
