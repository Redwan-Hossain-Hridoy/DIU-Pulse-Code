import 'dart:async';

import 'package:diu_pulse/core/services/app_update.dart';
import 'package:diu_pulse/core/services/crash_report.dart';
import 'package:diu_pulse/core/services/push_service.dart';
import 'package:diu_pulse/data/models/admin.dart';
import 'package:diu_pulse/data/models/engagement.dart';
import 'package:diu_pulse/data/models/event.dart';
import 'package:diu_pulse/data/models/notification.dart';
import 'package:diu_pulse/features/my_club/my_club_screen.dart';
import 'package:diu_pulse/features/super_admin/admin_pdfs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phase 3 rules without screens (B17.3.1).
void main() {
  group('CR-03.6 / CR-04.1 feedback and the My Club dashboard', () {
    test('"4.3 ★ from 27 ratings"; no ratings yet', () {
      expect(ratingLabel(4.3, 27), '4.3 ★ from 27 ratings');
      expect(ratingLabel(5, 1), '5.0 ★ from 1 rating');
      expect(ratingLabel(null, 0), 'No ratings yet');
      final s = FeedbackSummary.fromJson({
        'average': 4.3,
        'count': 27,
        'comments': [
          {'id': 'a', 'number': 1, 'comment': 'Great', 'created_at': '2026-11-20T10:00:00Z', 'hidden': false},
          {'id': 'b', 'number': 2, 'comment': 'Too long', 'created_at': '2026-11-20T11:00:00Z', 'hidden': true},
        ],
      });
      expect(s.label, '4.3 ★ from 27 ratings');
      expect(s.comments.map((c) => c.number), [1, 2]);
      expect(s.comments.last.hidden, isTrue);
    });

    test('the dashboard has three numbers and the rating — no Interested number (D-1.1-5, D-1.1-8)', () {
      final d = ClubDashboard.fromJson({
        'upcoming': 4,
        'drafts': 2,
        'reports': 1,
        'rating_sum': 43,
        'rating_count': 10,
        'next_draft_deletion': {'at': '2027-01-05T08:00:00Z', 'rule': 'idle'},
        'event_ratings': {
          'ev-1': {'average': 4.5, 'count': 2},
        },
      });
      expect([d.upcoming, d.drafts, d.reports], [4, 2, 1]);
      expect(d.ratingAverage, closeTo(4.3, 0.001));
      expect(d.eventRatings['ev-1'], (4.5, 2));
      expect(d.nextDraftRule, DraftRule.idle);
    });

    test('the drafts notice names the date and the rule that comes first (CR-04.1.3)', () {
      expect(draftNotice(2, DateTime.utc(2027, 1, 5, 4), DraftRule.idle),
          'You have 2 drafts — the oldest will be deleted on 5 Jan (60 days without edits)');
      expect(draftNotice(1, DateTime.utc(2026, 12, 22, 4), DraftRule.end),
          'You have 1 draft — it will be deleted on 22 Dec (24 hours after its planned end)');
    });

    test('organizer messages and announcements have their own alert colours (CR-18.2.3)', () {
      expect(NotifType.organizerMessage.tone, AlertTone.message);
      expect(NotifType.announcement.tone, AlertTone.announcement);
      expect(NotifType.feedbackRequest.tone, AlertTone.reminder);
    });

    test('a duplicated photo is a new slot that shows the original picture (CR-04.2.3)', () {
      const p = EventPhoto(id: 'ph1', eventId: 'ev', fullPath: 'org/ev/a_full.webp', thumbPath: 'org/ev/a_thumb.webp');
      final slot = PhotoSlot.copy(p);
      expect(slot.isNew, isTrue);
      expect(slot.displayPath, 'org/ev/a_thumb.webp');
      expect(slot.localPath, 'copy:ph1');
    });
  });

  group('CR-05.5 App settings', () {
    SettingSpec spec(String key) => AppSettingsSpec.all.firstWhere((s) => s.key == key);

    test('max_lead_days can be 30 but not 70 or 10 (CR-01 check 2)', () {
      expect(spec('max_lead_days').problem('30'), isNull);
      expect(spec('max_lead_days').problem('70'), 'Use a value from 14 to 60.');
      expect(spec('max_lead_days').problem('10'), 'Use a value from 14 to 60.');
      expect(spec('max_lead_days').problem('x'), 'Enter a whole number.');
    });

    test('photo size 5–20 MB, email budget 0–250, reply text up to 60 characters', () {
      expect(spec('max_photo_mb').problem('20'), isNull);
      expect(spec('max_photo_mb').problem('21'), isNotNull);
      expect(spec('max_photo_mb').problem('4'), isNotNull);
      expect(spec('email_daily_budget').problem('0'), isNull);
      expect(spec('email_daily_budget').problem('251'), isNotNull);
      expect(spec('support_reply_text').problem('x' * 61), 'Use 3–60 characters.');
    });

    test('only release downloads of the release repository; 64-character hashes; 5 lines of notes (CR-25)', () {
      expect(spec('apk_url').problem('https://example.com/diu-pulse.apk'), contains('diu-pulse-releases'));
      expect(
          spec('apk_url').problem(
              'https://github.com/Redwan-Hossain-Hridoy/diu-pulse-releases/releases/download/v1.1.1/diu-pulse-1.1.1.apk'),
          isNull);
      expect(spec('apk_sha256').problem('abc'), contains('64 characters'));
      expect(spec('apk_sha256').problem('a' * 64), isNull);
      expect(spec('latest_app_notes').problem('1\n2\n3\n4\n5\n6'), contains('5 lines'));
      expect(spec('min_app_version').originalOnly, isTrue);
      expect(spec('min_app_version').confirm, 'Everyone below this version will be blocked until they update.');
      expect(spec('terms_version').confirm, 'Everyone must accept again at next sign-in.');
      expect(spec('terms_version').problem('1.1'), isNull);
      expect(spec('latest_app_version').problem('1.1'), 'Enter a version like 1.1.0.');
    });
  });

  group('CR-05.6 Activity Log', () {
    test('types match the database rule', () {
      expect(ActivityType.of('event.published'), ActivityType.events);
      expect(ActivityType.of('admin.created'), ActivityType.admins);
      expect(ActivityType.of('staff_directory.exported'), ActivityType.admins);
      expect(ActivityType.of('category.deleted'), ActivityType.organizers);
      expect(ActivityType.of('feedback.hidden'), ActivityType.reports);
      expect(ActivityType.of('settings.changed'), ActivityType.settings);
      expect(ActivityType.of('cleanup.nightly'), ActivityType.system);
    });

    test('new log lines read as sentences', () {
      ActivityEntry e(String action, String label, [Map<String, dynamic> d = const {}]) =>
          ActivityEntry(id: 1, action: action, actorName: 'Rahim', targetLabel: label, details: d, createdAt: DateTime.utc(2026));
      expect(e('settings.changed', 'max_lead_days', {'old': 60, 'new': 30}).sentence,
          'Rahim changed max_lead_days from 60 to 30');
      expect(e('event.unpublished', 'AI Workshop', {'reason': 'Wrong date'}).sentence,
          'Rahim unpublished "AI Workshop": Wrong date');
      expect(e('announcement.sent', 'Campus closed').sentence, 'Rahim sent the announcement "Campus closed"');
    });
  });

  group('CR-05.4 / CR-05.6 PDFs', () {
    test('the monthly report is a PDF without an Interested total', () async {
      final r = MonthlyReport.fromJson({
        'month': '2026-11-01',
        'totals': {'published': 12, 'cancelled': 1, 'postponed': 2, 'messages': 3, 'announcements': 1, 'reports': 4,
          'reports_closed': 2, 'reports_dismissed': 1, 'reports_unpublished': 1},
        'rating': {'sum': 43, 'count': 10},
        'by_category': [{'name': 'Tech', 'published': 7}],
        'by_organizer': [{'name': 'CPC', 'published': 5, 'cancelled': 1, 'postponed': 0, 'rating_sum': 9, 'rating_count': 2}],
      });
      expect(r.reportsOther, 0);
      expect(r.averageRating, '4.3 ★ from 10 ratings');
      expect(r.byOrganizer.single.rating, '4.5 ★ (2)');
      final bytes = await MonthlyReportPdf.build(r, createdBy: 'Tester');
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    test('PDF text stays readable with the built-in fonts (Latin-1)', () {
      expect(AdminPdf.safe('4.3 ★ — “Hackathon” · Dhaka'), '4.3  stars - "Hackathon" · Dhaka');
      expect(AdminPdf.safe('ঢাকা'), '????');
    });

    test('the Activity Log export is a PDF', () async {
      final bytes = await ActivityLogPdf.build([
        ActivityEntry(id: 1, action: 'event.published', actorName: 'A', targetLabel: 'X', createdAt: DateTime.utc(2026)),
      ], 'Events', createdBy: 'Tester');
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });
  });

  group('CR-25 updates', () {
    test('the GitHub build is the default; the Play build is chosen with DISTRIBUTION=play', () {
      expect(Distribution.isPlay, isFalse);
    });

    test('update settings: reason line, link and hash checks', () {
      final c = UpdateConfig.fromConfig({
        'latest_app_version': '1.1.1',
        'latest_app_notes': 'Security fix for sign-in\nFaster Feed',
        'apk_url': 'https://github.com/Redwan-Hossain-Hridoy/diu-pulse-releases/releases/download/v1.1.1/diu-pulse-1.1.1.apk',
        'apk_sha256': 'A' * 64,
        'min_app_version': '1.0.0',
      });
      expect(c.reason, 'Security fix for sign-in');
      expect(c.noteLines, hasLength(2));
      expect(c.apkLinkOk, isTrue);
      expect(c.hashOk, isTrue, reason: 'stored in lower case');
      expect(UpdateConfig.fromConfig({'apk_url': 'https://github.com/x/y/releases/download/v1/a.apk'}).apkLinkOk, isFalse);
      expect(c.playReleaseExists, isFalse);
    });

    test('"Update available" for a newer version; Later hides it for 3 days or until a newer one (CR-25.3)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.utc(2026, 12, 1, 10);
      const c = UpdateConfig(latestVersion: '1.1.1');
      expect(UpdateNotice.offer(c, '1.1.0', prefs, now), '1.1.1');
      expect(UpdateNotice.offer(c, '1.1.1', prefs, now), isNull);
      await UpdateNotice.later(prefs, '1.1.1', now);
      expect(UpdateNotice.offer(c, '1.1.0', prefs, now.add(const Duration(days: 2))), isNull);
      expect(UpdateNotice.offer(c, '1.1.0', prefs, now.add(const Duration(days: 3, minutes: 1))), '1.1.1');
      expect(UpdateNotice.offer(const UpdateConfig(latestVersion: '1.2.0'), '1.1.0', prefs, now), '1.2.0',
          reason: 'an even newer version shows again');
      expect(UpdateNotice.checkDue(prefs, now), isTrue);
      await UpdateNotice.markChecked(prefs, now);
      expect(UpdateNotice.checkDue(prefs, now.add(const Duration(hours: 23))), isFalse);
      expect(UpdateNotice.checkDue(prefs, now.add(const Duration(hours: 24))), isTrue);
    });

    test('a link outside the release repository or a missing hash stops before downloading (CR-25.5.2)', () async {
      Future<void> never() => Completer<void>().future;
      await expectLater(
        ApkUpdater.download(const UpdateConfig(latestVersion: '1.2.0', apkUrl: 'https://evil.example/a.apk', apkSha256: ''),
            onProgress: (_) {}, cancel: never()),
        throwsA(isA<UpdateDownloadException>().having((e) => e.message, 'message', contains('not a DIU Pulse release'))),
      );
      expect(UpdateDownloadException.damaged, 'The download is damaged. Please try again.');
    });
  });

  group('CR-27 privacy and announcements', () {
    test('crash reports carry no emails, phone numbers, IDs or long numbers (CR-27.4.1)', () {
      final s = CrashReport.scrub(
          'Failed for rahim@diu.edu.bd 01712345678 id 0242310005101727 user 3f0e1c2a-1b2c-4d5e-8f90-123456789abc');
      expect(s, isNot(contains('rahim@')));
      expect(s, isNot(contains('01712345678')));
      expect(s, isNot(contains('0242310005101727')));
      expect(s, isNot(contains('3f0e1c2a')));
      expect(s, contains('<email>'));
    });

    test('every phone with notifications on hears announcements; master off hears nothing (CR-05.3.2)', () {
      const on = NotificationPrefs.defaults;
      expect(PushService.desiredTopics(on, Follows.none), containsAll(['announcements', 'all_new_events']));
      expect(PushService.desiredTopics(on.copyWith(frequency: NotifFrequency.minimal), Follows.none), {'announcements'});
      expect(PushService.desiredTopics(on.copyWith(master: false), Follows.none), isEmpty);
    });
  });
}
