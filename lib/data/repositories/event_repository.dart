import '../models/engagement.dart';
import '../models/event.dart';

/// Events, photos, Interested marks, reports and insights (spec 5, 7, R4; v3.0 CR-13).
abstract class EventRepository {
  // ── Reading ──────────────────────────────────────────────────────────
  /// Feed page (15 per page). Ended events are not listed; drafts only
  /// when [FeedQuery.includeDrafts] (Super Admin Events tab).
  Future<List<EventItem>> feedPage(FeedQuery query, {int offset = 0, int limit = 15, EventItem? after});

  /// "Happening today" strip: events starting today or still running.
  Future<List<EventItem>> happeningToday();

  /// One event with all its photos, or null when it no longer exists.
  Future<EventItem?> getEvent(String id);

  /// Lightweight rows for the calendar (spec 8.2): visible month ± 1 week.
  Future<List<EventItem>> calendarRange(DateTime fromUtc, DateTime toUtc);

  /// My Club: every event of one organizer, including drafts.
  Future<List<EventItem>> organizerEvents(String organizerId);

  // ── Writing (admins of the organizer, Super Admins) ─────────────────
  /// Creates a draft, uploads its photos and returns the new id.
  Future<String> createDraft(EventDraft draft, {void Function(String step)? onProgress});

  /// Saves edits and synchronises photos (upload new, delete removed).
  Future<void> updateEvent(EventItem original, EventDraft draft, {void Function(String step)? onProgress});

  /// CR-10.2 – checks a video link (server function link-preview): final
  /// address, platform, type, title, duration and picture. Never throws: a
  /// failed check returns [VideoInfo.checked] false (CR-10.2.5).
  Future<VideoInfo> checkVideoLink(String url);

  Future<void> publish(String eventId);
  Future<void> cancel(String eventId, String note);
  Future<void> postpone(String eventId, DateTime startsAt, DateTime? endsAt, String note);

  /// Deletes the photo files through the Storage API, then the event (spec 7.3).
  Future<void> deleteEvent(EventItem event);

  // ── People ──────────────────────────────────────────────────────────
  /// CR-13.1 – marks or unmarks the event; returns the new state. The number
  /// of interested people is never returned to the person who taps.
  Future<bool> toggleInterest(String eventId);

  /// The signed-in person's Interested events, soonest first.
  Future<List<EventItem>> interestedEvents();

  Future<void> report(String eventId, ReportReason reason, String? details);
  /// CR-07 – counts of all upcoming events (no 14-day window).
  Future<InsightsSummary> insights();

  /// CR-07.3.3 – the events behind an Insights number, soonest first,
  /// paged, with the same counting rule. [follows] is used for
  /// [InsightList.following].
  Future<List<EventItem>> insightEvents(
    InsightList list, {
    String? categoryId,
    Set<String> followedOrganizers = const {},
    Set<String> followedCategories = const {},
    int offset = 0,
    int limit = 15,
  });

  /// CR-02.6.4 – upcoming events per organizer and category (pulse icon).
  Future<UpcomingCounts> upcomingCounts();
  Future<List<ReportItem>> openReports();
  /// CR-20.4 – Super Admins: Close or Dismiss (Unpublish comes with CR-05.2).
  Future<void> reviewReport(String reportId, ReportStatus status);

  /// CR-20.1 – reports on my organizer's events, without the reporter's
  /// name or email (CR-20.2).
  Future<List<ReportItem>> myOrganizerReports();

  /// CR-20.3 – a note for the Super Admins (≤ 300 characters) and/or
  /// "Mark as fixed".
  Future<void> respondToReport(String reportId, String response, {required bool markFixed});

  // ── Phase 3: feedback, messages, dashboard, unpublish ───────────────
  /// CR-03.6 – can the signed-in person rate the event now?
  Future<FeedbackState> feedbackState(String eventId);

  /// The person's own rating, if any.
  Future<MyFeedback?> myFeedback(String eventId);

  /// One rating per person and event; a new one replaces it (CR-03.6.4).
  Future<void> rateEvent(String eventId, int stars, String? comment);

  /// Average, number of ratings and numbered comments, never the authors
  /// (organizer's Admins and Super Admins).
  Future<FeedbackSummary> feedbackSummary(String eventId);

  /// CR-03.6.6 – Admins hide (or show again); Super Admins delete.
  Future<void> hideFeedback(String feedbackId, bool hidden);
  Future<void> deleteFeedback(String feedbackId);

  /// CR-04.4 – messages to interested people (3 per event per day).
  Future<List<EventMessage>> eventMessages(String eventId);
  Future<void> sendEventMessage(String eventId, String body);

  /// CR-05.2 – back to drafts with a reason (Super Admins).
  Future<void> unpublish(String eventId, String reason);

  /// CR-04.1 – the My Club cards, rating and next draft deletion.
  Future<ClubDashboard> clubDashboard(String organizerId);

  /// CR-05.1.3 – all drafts, or events starting in the next 24 hours
  /// (Super Admins), soonest first.
  Future<List<EventItem>> attentionEvents({required bool drafts});

  /// CR-01.7 – registration closes within 3 days, soonest first, up to 10.
  Future<List<EventItem>> registrationClosingSoon();

  // ── Helpers ─────────────────────────────────────────────────────────
  /// Public CDN address of a stored photo (or a local/asset path in demo mode).
  String photoUrl(String path);

  /// Event ids that changed (Realtime, spec 8.1). Emits '*' for "reload all".
  Stream<String> changes();

  /// Spec 8.1 – one Realtime channel while the app is in the foreground.
  Future<void> startLive();
  Future<void> stopLive();
}
