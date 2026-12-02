import '../../core/utils/formatters.dart';
import '../models/event.dart';
import '../models/notification.dart';
import '../models/profile.dart';
import 'demo_store.dart';

/// Who a demo inbox item is for (mirrors the `audience` column, spec 9.9).
enum DemoAudience { users, everyone, organizerAdmins, superAdmins }

class DemoNotice {
  DemoNotice({
    required this.id,
    required this.type,
    required this.audience,
    required this.title,
    required this.body,
    required this.createdAt,
    this.users = const {},
    this.organizerId,
    this.categoryId,
    this.eventId,
    this.actorId,
  });

  final String id;
  final NotifType type;
  final DemoAudience audience;
  final String title;
  final String body;
  final DateTime createdAt;
  final Set<String> users;
  final String? organizerId;
  final String? categoryId;
  final String? eventId;
  final String? actorId;
  final Set<String> readBy = {};

  /// People who deleted this alert from their own list (CR-18.3.4).
  final Set<String> dismissedBy = {};
}

/// The demo version of the `notify` Edge Function and `my_inbox()`: event
/// changes made in demo mode appear in the other demo accounts' Alerts.
class DemoNotices {
  DemoNotices(this._s);

  final DemoStore _s;
  final items = <DemoNotice>[];
  final prefs = <String, NotificationPrefs>{};
  final follows = <String, Follows>{};

  void _add(DemoNotice n) {
    items.insert(0, n);
    _s.notify('notifications');
  }

  DemoNotice _notice(
    NotifType type,
    DemoAudience audience,
    String title,
    String body, {
    Set<String> users = const {},
    String? organizerId,
    String? categoryId,
    String? eventId,
    String? actorId,
    Duration ago = Duration.zero,
  }) =>
      DemoNotice(
        id: _s.newId('ntf'),
        type: type,
        audience: audience,
        title: title,
        body: body,
        createdAt: DateTime.now().toUtc().subtract(ago),
        users: users,
        organizerId: organizerId,
        categoryId: categoryId,
        eventId: eventId,
        actorId: actorId,
      );

  Set<String> _audienceOf(String eventId) => _s.interestedIn(eventId);

  String _where(EventItem e) => '${e.organizerName} · ${Fmt.dateTime(e.startsAt)}${e.venue.isEmpty ? '' : ' · ${e.venue}'}';

  /// Sample alerts so every demo account has something to look at.
  void seed() {
    final list = _s.events.values.toList();
    EventItem? find(bool Function(EventItem e) test) {
      for (final e in list) {
        if (test(e)) return e;
      }
      return null;
    }

    final published = list.where((e) => e.status == EventStatus.published).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    for (final (i, e) in published.take(3).indexed) {
      items.add(_notice(NotifType.newEvent, DemoAudience.everyone, 'New event: ${e.title}', _where(e),
          organizerId: e.organizerId, categoryId: e.categoryId, eventId: e.id, ago: Duration(hours: 3 + i * 9)));
    }
    final cancelled = find((e) => e.status == EventStatus.cancelled);
    if (cancelled != null) {
      items.add(_notice(NotifType.eventCancelled, DemoAudience.users, 'Cancelled: ${cancelled.title}',
          'Reason: ${cancelled.statusNote ?? 'see the event'}',
          users: _audienceOf(cancelled.id), eventId: cancelled.id, ago: const Duration(hours: 5)));
    }
    final postponed = find((e) => e.status == EventStatus.postponed);
    if (postponed != null) {
      items.add(_notice(NotifType.eventPostponed, DemoAudience.users, 'Postponed: ${postponed.title}',
          'New date: ${Fmt.dateTime(postponed.startsAt)}. ${postponed.statusNote ?? ''}'.trim(),
          users: _audienceOf(postponed.id), eventId: postponed.id, ago: const Duration(hours: 20)));
    }
    for (final e in published.take(4)) {
      final interested = _s.interestedIn(e.id);
      if (interested.isEmpty) continue;
      items.add(_notice(NotifType.eventReminder, DemoAudience.users, 'Reminder: ${e.title} is coming up',
          '${Fmt.dateTime(e.startsAt)}${e.venue.isEmpty ? '' : ' · ${e.venue}'} · ${e.organizerName}',
          users: interested, eventId: e.id, ago: const Duration(minutes: 40)));
      break;
    }
    final cpc = _s.organizerNamed('Computer and Programming Club');
    final cpcEvent = find((e) => e.organizerId == cpc.id && e.status != EventStatus.draft);
    if (cpcEvent != null) {
      items.add(_notice(NotifType.coadminChange, DemoAudience.organizerAdmins,
          'Sadia Islam edited “${cpcEvent.title}”', 'New venue: ${cpcEvent.venue}',
          organizerId: cpc.id, eventId: cpcEvent.id, actorId: 'u-admin2', ago: const Duration(hours: 26)));
    }
    final reported = published.isEmpty ? null : published.last;
    if (reported != null) {
      items.add(_notice(NotifType.newReport, DemoAudience.superAdmins, 'New report: ${reported.title}',
          'Reason: false information', eventId: reported.id, actorId: 'u-student2', ago: const Duration(hours: 2)));
    }
    items.add(_notice(NotifType.adminChange, DemoAudience.superAdmins, 'Admin added: Sadia Islam',
        'Computer and Programming Club · by Nusrat Jahan', actorId: 'u-super', ago: const Duration(days: 2)));
    items.add(_notice(NotifType.accountChange, DemoAudience.users, 'You are now an Admin',
        'You manage Computer and Programming Club.', users: {'u-admin2'}, ago: const Duration(days: 2)));
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  // ── Event changes (what the notify function does on the server) ─────

  void eventChanged(EventItem? before, EventItem after, String? actorId) {
    final people = _audienceOf(after.id)..remove(actorId);
    // CR-05.2.4 – publishing an unpublished event again is not news.
    if (before != null && before.status == EventStatus.draft && before.unpublishReason != null) return;
    if (after.status == EventStatus.published && (before == null || before.status == EventStatus.draft)) {
      _add(_notice(NotifType.newEvent, DemoAudience.everyone, 'New event: ${after.title}', _where(after),
          organizerId: after.organizerId, categoryId: after.categoryId, eventId: after.id, actorId: actorId));
      return;
    }
    if (before == null) return;
    final actor = (actorId == null ? null : _s.profileById(actorId)?.fullName) ?? 'Someone';
    final moved = before.startsAt != after.startsAt || before.endsAt != after.endsAt;
    String? title, body, verb;
    NotifType? type;
    if (after.status == EventStatus.cancelled && before.status != EventStatus.cancelled) {
      type = NotifType.eventCancelled;
      title = 'Cancelled: ${after.title}';
      body = 'Reason: ${after.statusNote ?? ''}';
      verb = 'cancelled';
    } else if (after.status == EventStatus.postponed && (before.status != EventStatus.postponed || moved)) {
      type = NotifType.eventPostponed;
      title = 'Postponed: ${after.title}';
      body = 'New date: ${Fmt.dateTime(after.startsAt)}. ${after.statusNote ?? ''}'.trim();
      verb = 'postponed';
    } else {
      final changes = [
        if (moved) 'New time: ${Fmt.dateTime(after.startsAt)}',
        if (before.venue != after.venue) 'New venue: ${after.venue}',
        if (before.title != after.title) 'Renamed from “${before.title}”',
      ];
      if (changes.isEmpty || after.status == EventStatus.draft) return;
      type = NotifType.eventUpdated;
      title = 'Updated: ${after.title}';
      body = changes.join(' · ');
      verb = 'edited';
    }
    if (people.isNotEmpty) {
      _add(_notice(type, DemoAudience.users, title, body, users: people, eventId: after.id));
    }
    _add(_notice(NotifType.coadminChange, DemoAudience.organizerAdmins, '$actor $verb “${after.title}”', body,
        organizerId: after.organizerId, eventId: after.id, actorId: actorId));
  }

  void eventDeleted(EventItem e, String? actorId) {
    if (e.status == EventStatus.draft) return;
    final people = _audienceOf(e.id)..remove(actorId);
    final actor = (actorId == null ? null : _s.profileById(actorId)?.fullName) ?? 'Someone';
    final body = '${e.organizerName} removed this event (${Fmt.dateTime(e.startsAt)}).';
    // Items linked to the deleted event disappear with it (spec 9.9).
    items.removeWhere((n) => n.eventId == e.id);
    if (people.isNotEmpty) {
      _add(_notice(NotifType.eventCancelled, DemoAudience.users, 'Removed: ${e.title}', body, users: people));
    }
    _add(_notice(NotifType.coadminChange, DemoAudience.organizerAdmins, '$actor deleted “${e.title}”', body,
        organizerId: e.organizerId, actorId: actorId));
  }

  void reported(EventItem e, String reporterId, String reason) {
    _add(_notice(NotifType.newReport, DemoAudience.superAdmins, 'New report: ${e.title}', 'Reason: $reason',
        eventId: e.id, actorId: reporterId));
    // CR-20.5 – the organizer's Admins too (never the reporter's name).
    _add(_notice(NotifType.reportOnEvent, DemoAudience.organizerAdmins, 'New report on ${e.title}: $reason',
        'Open My Club → Reports to respond.',
        eventId: e.id, actorId: reporterId, organizerId: e.organizerId));
  }

  /// CR-20.4 – the outcome for the organizer's Admins.
  void reportOutcome(EventItem e, String outcome) {
    _add(_notice(NotifType.reportOutcome, DemoAudience.organizerAdmins, 'Report reviewed: ${e.title}',
        'Outcome: $outcome', eventId: e.id, actorId: _s.currentProfile?.id, organizerId: e.organizerId));
  }

  /// CR-04.4.3 – "Message from (organizer): (event)" to interested people.
  void organizerMessage(EventItem e, String body) {
    final people = _audienceOf(e.id)..remove(_s.currentProfile?.id);
    if (people.isEmpty) return;
    _add(_notice(NotifType.organizerMessage, DemoAudience.users, 'Message from ${e.organizerName}: ${e.title}', body,
        users: people, eventId: e.id));
  }

  /// CR-05.3 – one item for everyone.
  void announcement(String title, String body) {
    _add(_notice(NotifType.announcement, DemoAudience.everyone, title, body, actorId: _s.currentProfile?.id));
  }

  /// CR-05.2.3 – the organizer's Admins hear why; interested people do not.
  void unpublished(EventItem e, String reason) {
    _add(_notice(NotifType.reportOutcome, DemoAudience.organizerAdmins, 'Unpublished for review: ${e.title}',
        'Reason: $reason. Fix the event and publish it again.',
        eventId: e.id, actorId: _s.currentProfile?.id, organizerId: e.organizerId));
  }

  /// CR-03.6.1 – "How was (event)?" (the demo sends it when asked).
  void feedbackRequest(EventItem e, Set<String> people) {
    if (people.isEmpty) return;
    _add(_notice(NotifType.feedbackRequest, DemoAudience.users, 'How was ${e.title}?',
        'Rate it with 1–5 stars. ${e.organizerName} sees only the average and anonymous comments.',
        users: people, eventId: e.id));
  }

  // ── my_inbox() ─────────────────────────────────────────────────────────

  List<DemoNotice> visibleTo(Profile me) {
    final f = follows[me.id] ?? Follows.none;
    final p = prefs[me.id] ?? NotificationPrefs.defaults;
    final from = (me.createdAt ?? DateTime.utc(2000)).subtract(const Duration(days: 1));
    return [
      for (final n in items)
        if (n.createdAt.isAfter(from) && n.actorId != me.id && !n.dismissedBy.contains(me.id) && _matches(n, me, f, p))
          n,
    ];
  }

  bool _matches(DemoNotice n, Profile me, Follows f, NotificationPrefs p) => switch (n.audience) {
        DemoAudience.users => n.users.contains(me.id),
        DemoAudience.everyone => n.type != NotifType.newEvent ||
            (p.newEvents &&
                (f.isEmpty || f.organizers.contains(n.organizerId) || f.categories.contains(n.categoryId))),
        DemoAudience.organizerAdmins => me.isAdmin &&
            me.organizerId == n.organizerId &&
            (n.type != NotifType.coadminChange || p.adminCoadminChanges) &&
            (n.type != NotifType.reportOnEvent || p.adminReports),
        DemoAudience.superAdmins => me.isSuperAdmin &&
            (n.type != NotifType.newReport || p.superNewReports) &&
            (n.type != NotifType.adminChange || p.superAdminChanges),
      };
}
