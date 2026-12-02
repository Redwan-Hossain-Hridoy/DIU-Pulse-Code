/// Phase 3 models: feedback (CR-03.6), organizer messages (CR-04.4), the
/// My Club dashboard (CR-04.1), Super Admin Overview numbers (CR-05.1),
/// the monthly report (CR-05.4), App settings (CR-05.5) and Activity Log
/// filters (CR-05.6). None of them carries an Interested number (D-1.1-5).
library;

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();
int _i(Object? v) => (v as num?)?.toInt() ?? 0;

// ── Feedback (CR-03.6) ─────────────────────────────────────────────────

/// Whether the signed-in person can rate an event now.
enum FeedbackState {
  open('open'),
  notEnded('not_ended'),
  notInterested('not_interested'),
  cancelled('cancelled'),
  gone('gone');

  const FeedbackState(this.db);
  final String db;

  static FeedbackState parse(Object? v) =>
      FeedbackState.values.firstWhere((s) => s.db == v, orElse: () => FeedbackState.gone);
}

class MyFeedback {
  const MyFeedback({required this.stars, this.comment});

  final int stars;
  final String? comment;
}

class FeedbackComment {
  const FeedbackComment({
    required this.id,
    required this.number,
    required this.comment,
    required this.createdAt,
    this.hidden = false,
  });

  final String id;

  /// 1, 2, 3 … in the order they were written — never who wrote them.
  final int number;
  final String comment;
  final DateTime createdAt;
  final bool hidden;

  factory FeedbackComment.fromJson(Map<String, dynamic> j) => FeedbackComment(
        id: j['id'] as String,
        number: _i(j['number']),
        comment: (j['comment'] ?? '') as String,
        createdAt: _date(j['created_at'])!,
        hidden: j['hidden'] == true,
      );
}

class FeedbackSummary {
  const FeedbackSummary({this.average, this.count = 0, this.comments = const []});

  final double? average;
  final int count;
  final List<FeedbackComment> comments;

  bool get isEmpty => count == 0;

  /// "4.3 ★ from 27 ratings" (CR-03.6.2 acceptance).
  String get label => ratingLabel(average, count);

  factory FeedbackSummary.fromJson(Map<String, dynamic> j) => FeedbackSummary(
        average: (j['average'] as num?)?.toDouble(),
        count: _i(j['count']),
        comments: [
          for (final c in (j['comments'] ?? const []) as List) FeedbackComment.fromJson(Map<String, dynamic>.from(c as Map)),
        ],
      );
}

String ratingLabel(double? average, int count) {
  if (count == 0 || average == null) return 'No ratings yet';
  return '${average.toStringAsFixed(1)} ★ from $count ${count == 1 ? 'rating' : 'ratings'}';
}

// ── Organizer messages (CR-04.4) ───────────────────────────────────────

class EventMessage {
  const EventMessage({required this.id, required this.body, required this.createdAt, this.senderName});

  final String id;
  final String body;
  final DateTime createdAt;
  final String? senderName;

  factory EventMessage.fromJson(Map<String, dynamic> j) => EventMessage(
        id: j['id'] as String,
        body: (j['body'] ?? '') as String,
        createdAt: _date(j['created_at'])!,
        senderName: j['sender_name'] as String?,
      );
}

// ── My Club dashboard (CR-04.1, your decision D-1.1-8: three cards) ────

enum DraftRule { end, idle }

class ClubDashboard {
  const ClubDashboard({
    this.upcoming = 0,
    this.drafts = 0,
    this.reports = 0,
    this.ratingSum = 0,
    this.ratingCount = 0,
    this.nextDraftDeletion,
    this.nextDraftRule = DraftRule.idle,
    this.eventRatings = const {},
  });

  final int upcoming;
  final int drafts;
  final int reports;
  final int ratingSum;
  final int ratingCount;
  final DateTime? nextDraftDeletion;
  final DraftRule nextDraftRule;

  /// Event id → (average, count) of events that still have ratings.
  final Map<String, (double, int)> eventRatings;

  double? get ratingAverage => ratingCount == 0 ? null : ratingSum / ratingCount;

  factory ClubDashboard.fromJson(Map<String, dynamic> j) {
    final next = j['next_draft_deletion'] as Map?;
    final ratings = <String, (double, int)>{};
    for (final MapEntry(:key, :value) in ((j['event_ratings'] ?? const {}) as Map).entries) {
      final m = value as Map;
      ratings['$key'] = ((m['average'] as num).toDouble(), _i(m['count']));
    }
    return ClubDashboard(
      upcoming: _i(j['upcoming']),
      drafts: _i(j['drafts']),
      reports: _i(j['reports']),
      ratingSum: _i(j['rating_sum']),
      ratingCount: _i(j['rating_count']),
      nextDraftDeletion: next == null ? null : _date(next['at']),
      nextDraftRule: next?['rule'] == 'end' ? DraftRule.end : DraftRule.idle,
      eventRatings: ratings,
    );
  }
}

// ── Super Admin Overview (CR-05.1) ─────────────────────────────────────

class NeedsAttention {
  const NeedsAttention({
    this.reports = 0,
    this.drafts = 0,
    this.organizersWithoutAdmin = 0,
    this.suspendedAdmins = 0,
    this.starting24h = 0,
    this.emailLimitReached = false,
  });

  final int reports;
  final int drafts;
  final int organizersWithoutAdmin;
  final int suspendedAdmins;
  final int starting24h;
  final bool emailLimitReached;

  factory NeedsAttention.fromJson(Map<String, dynamic> j) => NeedsAttention(
        reports: _i(j['reports']),
        drafts: _i(j['drafts']),
        organizersWithoutAdmin: _i(j['organizers_without_admin']),
        suspendedAdmins: _i(j['suspended_admins']),
        starting24h: _i(j['starting_24h']),
        emailLimitReached: j['email_limit_reached'] == true,
      );
}

class WeekCount {
  const WeekCount(this.start, this.published);

  /// First day (Dhaka) of a 7-day period.
  final DateTime start;
  final int published;
}

class TopOrganizer {
  const TopOrganizer({required this.name, required this.published, this.id});

  final String? id;
  final String name;
  final int published;
}

class OverviewTrends {
  const OverviewTrends({this.weeks = const [], this.topOrganizers = const []});

  final List<WeekCount> weeks;
  final List<TopOrganizer> topOrganizers;

  factory OverviewTrends.fromJson(Map<String, dynamic> j) => OverviewTrends(
        weeks: [
          for (final w in (j['weeks'] ?? const []) as List)
            WeekCount(DateTime.parse((w as Map)['start'] as String), _i(w['published'])),
        ],
        topOrganizers: [
          for (final o in (j['top_organizers'] ?? const []) as List)
            TopOrganizer(
              id: (o as Map)['organizer_id'] as String?,
              name: (o['name'] ?? '') as String,
              published: _i(o['published']),
            ),
        ],
      );
}

class SimpleOrganizer {
  const SimpleOrganizer({required this.id, required this.name, required this.isClub});

  final String id;
  final String name;
  final bool isClub;
}

// ── Monthly report (CR-05.4) ───────────────────────────────────────────

class ReportRow {
  const ReportRow({required this.name, this.published = 0, this.cancelled = 0, this.postponed = 0, this.ratingSum = 0, this.ratingCount = 0});

  final String name;
  final int published;
  final int cancelled;
  final int postponed;
  final int ratingSum;
  final int ratingCount;

  String get rating => ratingCount == 0 ? '—' : '${(ratingSum / ratingCount).toStringAsFixed(1)} ★ ($ratingCount)';
}

class MonthlyReport {
  const MonthlyReport({
    required this.month,
    this.published = 0,
    this.cancelled = 0,
    this.postponed = 0,
    this.messages = 0,
    this.announcements = 0,
    this.reports = 0,
    this.reportsClosed = 0,
    this.reportsDismissed = 0,
    this.reportsUnpublished = 0,
    this.ratingSum = 0,
    this.ratingCount = 0,
    this.byCategory = const [],
    this.byOrganizer = const [],
  });

  final DateTime month;
  final int published;
  final int cancelled;
  final int postponed;
  final int messages;
  final int announcements;
  final int reports;
  final int reportsClosed;
  final int reportsDismissed;
  final int reportsUnpublished;
  final int ratingSum;
  final int ratingCount;
  final List<ReportRow> byCategory;
  final List<ReportRow> byOrganizer;

  /// Reports the event's deletion removed before a Super Admin reviewed them.
  int get reportsOther => (reports - reportsClosed - reportsDismissed - reportsUnpublished).clamp(0, 1 << 30);

  String get averageRating => ratingLabel(ratingCount == 0 ? null : ratingSum / ratingCount, ratingCount);

  factory MonthlyReport.fromJson(Map<String, dynamic> j) {
    final t = Map<String, dynamic>.from((j['totals'] ?? const {}) as Map);
    final r = Map<String, dynamic>.from((j['rating'] ?? const {}) as Map);
    return MonthlyReport(
      month: DateTime.parse(j['month'] as String),
      published: _i(t['published']),
      cancelled: _i(t['cancelled']),
      postponed: _i(t['postponed']),
      messages: _i(t['messages']),
      announcements: _i(t['announcements']),
      reports: _i(t['reports']),
      reportsClosed: _i(t['reports_closed']),
      reportsDismissed: _i(t['reports_dismissed']),
      reportsUnpublished: _i(t['reports_unpublished']),
      ratingSum: _i(r['sum']),
      ratingCount: _i(r['count']),
      byCategory: [
        for (final c in (j['by_category'] ?? const []) as List)
          ReportRow(name: ((c as Map)['name'] ?? '') as String, published: _i(c['published'])),
      ],
      byOrganizer: [
        for (final o in (j['by_organizer'] ?? const []) as List)
          ReportRow(
            name: ((o as Map)['name'] ?? '') as String,
            published: _i(o['published']),
            cancelled: _i(o['cancelled']),
            postponed: _i(o['postponed']),
            ratingSum: _i(o['rating_sum']),
            ratingCount: _i(o['rating_count']),
          ),
      ],
    );
  }
}

// ── App settings (CR-05.5) ─────────────────────────────────────────────

enum SettingKind { number, text, version, notes, link, hash }

class SettingSpec {
  const SettingSpec(this.key, this.label, this.meaning, this.kind,
      {this.min, this.max, this.maxLength, this.originalOnly = false, this.confirm, this.hint});

  final String key;
  final String label;
  final String meaning;
  final SettingKind kind;
  final int? min;
  final int? max;
  final int? maxLength;
  final bool originalOnly;

  /// Asked before saving (CR-05.5.2 / 05.5.3).
  final String? confirm;
  final String? hint;

  String get allowed => switch (kind) {
        SettingKind.number => '$min–$max',
        SettingKind.text => 'up to $maxLength characters',
        SettingKind.version => 'version number',
        SettingKind.notes => 'up to 5 lines',
        SettingKind.link => 'https link',
        SettingKind.hash => '64-character hash',
      };

  /// The phone's own check before the server's (same rules).
  String? problem(String raw) {
    final v = raw.trim();
    switch (kind) {
      case SettingKind.number:
        final n = int.tryParse(v);
        if (n == null) return 'Enter a whole number.';
        if (n < min! || n > max!) return 'Use a value from $min to $max.';
      case SettingKind.text:
        if (v.length < 3 || v.length > maxLength!) return 'Use 3–$maxLength characters.';
      case SettingKind.version:
        final re = key.endsWith('terms_version') || key.endsWith('privacy_version')
            ? RegExp(r'^\d{1,3}(\.\d{1,3}){1,2}$')
            : RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}$');
        if (!re.hasMatch(v)) return key.contains('app') ? 'Enter a version like 1.1.0.' : 'Enter a version like 1.1.';
      case SettingKind.notes:
        if (v.split('\n').length > 5 || v.length > 500) return 'Notes can have at most 5 lines (500 characters).';
      case SettingKind.link:
        if (v.isEmpty) return null;
        if (key == 'apk_url' && !AppSettingsSpec.apkUrlOk(v)) {
          return 'Use the download link of a release in github.com/${AppSettingsSpec.releaseRepo}.';
        }
        if (key == 'play_store_url' && !v.startsWith('https://play.google.com/store/apps/details?id=com.redwanhridoy.diupulse')) {
          return "Use the app's Google Play link.";
        }
      case SettingKind.hash:
        if (v.isNotEmpty && !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(v)) {
          return 'The SHA-256 hash has 64 characters 0–9 and a–f.';
        }
    }
    return null;
  }
}

class AppSettingsSpec {
  AppSettingsSpec._();

  /// CR-25.2.1 / CR-25.5.2 – the only repository updates come from.
  static const releaseRepo = 'Redwan-Hossain-Hridoy/diu-pulse-releases';

  static bool apkUrlOk(String url) => RegExp(
          r'^https://github\.com/Redwan-Hossain-Hridoy/diu-pulse-releases/releases/download/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\.apk$')
      .hasMatch(url);

  static const all = <SettingSpec>[
    SettingSpec('max_lead_days', 'Maximum days ahead', 'Latest event start', SettingKind.number, min: 14, max: 60),
    SettingSpec('max_photos', 'Maximum photos', 'Photos per event', SettingKind.number, min: 1, max: 5),
    SettingSpec('max_photo_mb', 'Maximum photo size (MB)', 'Largest photo that can be picked', SettingKind.number,
        min: 5, max: 20),
    SettingSpec('storage_quota_mb', 'Photo storage quota (MB)', 'For the storage warning', SettingKind.number,
        min: 100, max: 102400),
    SettingSpec('email_daily_budget', 'Event email budget', 'Event emails per day', SettingKind.number, min: 0, max: 250),
    SettingSpec('support_reply_text', 'Support reply text', 'Shown in Help', SettingKind.text, maxLength: 60),
    SettingSpec('min_app_version', 'Minimum app version', 'Below it the app cannot be used', SettingKind.version,
        originalOnly: true, confirm: 'Everyone below this version will be blocked until they update.'),
    SettingSpec('latest_app_version', 'Latest app version', 'For the update notice', SettingKind.version),
    SettingSpec('latest_app_notes', 'Update notes', 'Shown in the update notice', SettingKind.notes),
    SettingSpec('apk_url', 'APK link', 'GitHub release download', SettingKind.link,
        hint: 'https://github.com/$releaseRepo/releases/download/v1.1.0/diu-pulse-1.1.0.apk'),
    SettingSpec('apk_sha256', 'APK SHA-256', 'Checked after the download', SettingKind.hash),
    SettingSpec('terms_version', 'Terms version', 'Raising asks everyone to accept again', SettingKind.version,
        confirm: 'Everyone must accept again at next sign-in.'),
    SettingSpec('privacy_version', 'Privacy version', 'Raising asks everyone to accept again', SettingKind.version,
        confirm: 'Everyone must accept again at next sign-in.'),
    SettingSpec('play_store_url', 'Google Play link', "Used by the Play build's update notice", SettingKind.link,
        hint: 'https://play.google.com/store/apps/details?id=com.redwanhridoy.diupulse'),
  ];

  static String display(Object? v) => v == null ? '' : (v is String ? v : '$v');
}

// ── Activity Log filters (CR-05.6) ─────────────────────────────────────

enum ActivityType {
  events('events', 'Events'),
  admins('admins', 'Admins'),
  organizers('organizers', 'Organizers'),
  reports('reports', 'Reports'),
  settings('settings', 'Settings'),
  system('system', 'System');

  const ActivityType(this.db, this.label);
  final String db;
  final String label;

  /// Same rule as activity_type_of() in the database.
  static ActivityType of(String action) {
    bool p(String s) => action.startsWith(s);
    if (p('event.') || p('going_list.')) return events;
    if (p('admin.') || p('super_admin.') || p('original.') || p('account.') || p('staff')) return admins;
    if (p('organizer.') || p('category.')) return organizers;
    if (p('report.') || p('feedback.')) return reports;
    if (p('settings.')) return settings;
    return system;
  }
}

class ActivityFilter {
  const ActivityFilter({this.type, this.actorId, this.actorName, this.from, this.to, this.query = ''});

  final ActivityType? type;
  final String? actorId;
  final String? actorName;

  /// Dhaka calendar days, inclusive.
  final DateTime? from;
  final DateTime? to;
  final String query;

  bool get isEmpty => type == null && actorId == null && from == null && to == null && query.trim().isEmpty;

  ActivityFilter copyWith({
    ActivityType? Function()? type,
    (String?, String?)? actor,
    DateTime? Function()? from,
    DateTime? Function()? to,
    String? query,
  }) =>
      ActivityFilter(
        type: type == null ? this.type : type(),
        actorId: actor == null ? actorId : actor.$1,
        actorName: actor == null ? actorName : actor.$2,
        from: from == null ? this.from : from(),
        to: to == null ? this.to : to(),
        query: query ?? this.query,
      );

  Map<String, dynamic> toJson() => {
        if (type != null) 'type': type!.db,
        if (actorName != null) 'person': actorName,
        if (from != null) 'from': from!.toIso8601String().substring(0, 10),
        if (to != null) 'to': to!.toIso8601String().substring(0, 10),
        if (query.trim().isNotEmpty) 'search': query.trim(),
      };

  @override
  bool operator ==(Object other) =>
      other is ActivityFilter &&
      other.type == type &&
      other.actorId == actorId &&
      other.from == from &&
      other.to == to &&
      other.query == query;

  @override
  int get hashCode => Object.hash(type, actorId, from, to, query);
}

class ActivityPerson {
  const ActivityPerson(this.id, this.name);

  final String id;
  final String name;
}
