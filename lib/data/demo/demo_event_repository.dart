import 'dart:async';

import '../../core/config/app_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/rich/rich_doc.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/links.dart';
import '../../core/utils/video_platforms.dart';
import '../models/engagement.dart';
import '../models/event.dart';
import '../models/notification.dart';
import '../models/profile.dart';
import '../repositories/event_repository.dart';
import 'demo_store.dart';

/// Demo events follow the same rules as the database (date window, photo
/// limit, Interested until the end…), so the showcase behaves like the real app.
class DemoEventRepository implements EventRepository {
  DemoEventRepository(this._s);

  final DemoStore _s;

  Profile get _me {
    final p = _s.currentProfile;
    if (p == null) throw const AppException('Please sign in again.');
    return p;
  }

  bool _canManage(String organizerId) {
    final p = _s.currentProfile;
    if (p == null) return false;
    return p.isSuperAdmin || (p.isAdmin && p.organizerId == organizerId);
  }

  bool _visible(EventItem e) => e.status != EventStatus.draft || _canManage(e.organizerId);

  Iterable<EventItem> get _all => _s.events.keys.map(_s.eventFor);

  // ── Reading ──────────────────────────────────────────────────────────

  @override
  Future<List<EventItem>> feedPage(FeedQuery q, {int offset = 0, int limit = 15, EventItem? after}) async {
    await _s.latency();
    final now = DateTime.now().toUtc();
    final s = q.search.trim().toLowerCase();
    final list = _all.where((e) {
      if (!_visible(e)) return false;
      if (e.status == EventStatus.draft && !q.includeDrafts) return false;
      if (e.endsEffective.isBefore(now)) return false;
      if (q.organizerId != null && e.organizerId != q.organizerId) return false;
      if (q.categoryId != null && e.categoryId != q.categoryId) return false;
      if (q.registrationOpen && e.registrationState(now) != RegistrationState.open) return false;
      if (s.isNotEmpty &&
          !e.title.toLowerCase().contains(s) &&
          !e.venue.toLowerCase().contains(s) &&
          !e.organizerName.toLowerCase().contains(s)) {
        return false;
      }
      return true;
    }).toList();
    switch (q.sort) {
      case FeedSort.soonest:
        list.sort((a, b) => a.startsAt.compareTo(b.startsAt));
      case FeedSort.newest:
        list.sort((a, b) => (b.publishedAt ?? b.createdAt ?? now).compareTo(a.publishedAt ?? a.createdAt ?? now));
    }
    if (after != null) {
      final i = list.indexWhere((e) => e.id == after.id);
      return list.skip(i + 1).take(limit).toList();
    }
    return list.skip(offset).take(limit).toList();
  }

  @override
  Future<List<EventItem>> happeningToday() async {
    await _s.latency(200);
    final end = DhakaTime.startOfToday().add(const Duration(days: 1));
    final now = DateTime.now().toUtc();
    return _all
        .where((e) => e.status != EventStatus.draft && e.startsAt.isBefore(end) && !e.endsEffective.isBefore(now))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<EventItem?> getEvent(String id) async {
    await _s.latency(250);
    if (!_s.events.containsKey(id)) return null;
    final e = _s.eventFor(id);
    return _visible(e) ? e : null;
  }

  @override
  Future<List<EventItem>> calendarRange(DateTime fromUtc, DateTime toUtc) async {
    await _s.latency(200);
    return _all
        .where((e) =>
            e.status != EventStatus.draft && e.startsAt.isBefore(toUtc) && !e.endsEffective.isBefore(fromUtc))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<List<EventItem>> organizerEvents(String organizerId) async {
    await _s.latency();
    return _all.where((e) => e.organizerId == organizerId && _visible(e)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  // ── Writing ──────────────────────────────────────────────────────────

  /// The same rules as the database's events_before_write (CR-01, CR-09).
  void _validate(EventDraft d, {required bool live, bool datesChanged = true}) {
    if (d.endsAt != null && d.endsAt!.isBefore(d.startsAt)) {
      throw const AppException('The end must be after the start.');
    }
    if (d.endsAt != null && d.endsAt!.difference(d.startsAt) > AppRules.maxDuration) {
      throw const AppException('An event can last at most 7 days.');
    }
    if (live && datesChanged) _checkWindow(d.startsAt);
    final opens = d.registrationOpensAt, closes = d.registrationClosesAt;
    if (opens != null && closes == null) throw const AppException('Choose when registration closes.');
    if (opens != null && !opens.isBefore(closes!)) throw const AppException('Registration must open before it closes.');
    if (closes != null && closes.isAfter(d.startsAt)) {
      throw const AppException('Registration must close before the event starts.');
    }
    if (d.cardDateMode == CardDateMode.registrationDeadline && closes == null) {
      throw const AppException('The card can show the registration deadline only when registration closes is set.');
    }
    if (d.cardDateMode == CardDateMode.custom) {
      final t = (d.cardDateText ?? '').trim();
      if (t.runes.length < 3 || t.runes.length > 40 || t.contains('\n')) {
        throw const AppException('Write 3–40 characters for the card date, on one line.');
      }
    }
    final r = (d.registrationUrl ?? '').trim();
    if (r.isNotEmpty && !LinkRules.isSafe(r)) {
      throw const AppException(
          "The registration link doesn't look like a web link. Example: forms.gle/abc or https://example.com");
    }
    final v = (d.videoUrl ?? '').trim();
    if (v.isNotEmpty && !LinkRules.isSafe(v)) {
      throw const AppException("The video link doesn't look like a web link. Example: youtu.be/abc or https://example.com");
    }
    if (d.descriptionDoc != null && RichDoc.problem(d.descriptionDoc) != null) {
      throw const AppException(RichDoc.notAllowed);
    }
    final text = d.descriptionDoc != null ? RichDoc.plainText(d.descriptionDoc) : d.descriptionMd.trim();
    if (text.runes.length > 3000) throw const AppException('The description can have at most 3,000 characters.');
    if (live && text.runes.length < 20) throw const AppException('The description needs at least 20 characters.');
  }

  void _checkWindow(DateTime start) {
    final now = DateTime.now().toUtc();
    final days = _s.limits.maxLeadDays;
    if (start.isBefore(now.add(const Duration(minutes: 55)))) {
      throw const AppException('The event must start at least 1 hour from now.');
    }
    final latest = now.add(Duration(days: days));
    if (start.isAfter(latest.add(const Duration(minutes: 5)))) {
      throw AppException('The event can start at most $days days from now (by ${Fmt.shortDate(latest)}).');
    }
  }

  /// Fields of a draft as stored (the demo has no storage: covers point at
  /// the picture itself).
  Map<String, dynamic> _fields(EventDraft d, String id, List<EventPhoto> photos, EventItem? old) {
    final link = (d.videoUrl ?? '').trim();
    final doc = d.descriptionDoc;
    String? coverPath = old?.videoCoverPath;
    var coverSource = old?.videoCoverSource ?? VideoCoverSource.auto;
    if (link.isEmpty) {
      coverPath = null;
      coverSource = VideoCoverSource.auto;
    } else if (d.cover case final c?) {
      coverSource = c.source;
      coverPath = switch (c.source) {
        _ when c.copyPath != null => c.copyPath,
        VideoCoverSource.auto => c.thumbnailUrl,
        VideoCoverSource.photo => (c.photoIndex ?? 0) < photos.length ? photos[c.photoIndex ?? 0].fullPath : null,
        VideoCoverSource.picked => c.localPath,
      };
    }
    final info = d.video;
    return {
      'title': d.title.trim(),
      'venue': d.venue.trim(),
      'description_md': doc == null ? d.descriptionMd.trim() : '',
      'description_doc': doc,
      'description_text': doc == null ? d.descriptionMd.trim() : RichDoc.plainText(doc),
      'starts_at': d.startsAt.toUtc().toIso8601String(),
      'ends_at': d.endsAt?.toUtc().toIso8601String(),
      'video_url': link.isEmpty ? null : link,
      'video_platform': link.isEmpty ? null : (info?.platform ?? old?.videoPlatform),
      'video_kind': link.isEmpty ? null : (info?.kind ?? old?.videoKind),
      'video_title': link.isEmpty ? null : (info?.title ?? (info == null ? old?.videoTitle : null)),
      'video_duration_s': link.isEmpty ? null : (info?.durationS ?? (info == null ? old?.videoDurationS : null)),
      'video_playable': link.isNotEmpty && (info?.playable ?? old?.videoPlayable ?? false),
      'video_cover_path': coverPath,
      'video_cover_source': coverSource.db,
      'registration_url': (d.registrationUrl ?? '').trim().isEmpty ? null : d.registrationUrl!.trim(),
      'registration_opens_at': d.registrationOpensAt?.toUtc().toIso8601String(),
      'registration_closes_at': d.registrationClosesAt?.toUtc().toIso8601String(),
      'card_date_mode': d.cardDateMode.db,
      'card_date_text': d.cardDateMode == CardDateMode.custom ? d.cardDateText?.trim() : null,
      'thumb_path': photos.isEmpty ? null : photos.first.thumbPath,
      'photos': photos.map((p) => p.toJson()).toList(),
      'photo_count': photos.length,
    };
  }

  @override
  Future<VideoInfo> checkVideoLink(String url) async {
    await _s.latency(400);
    final clean = LinkRules.clean(url) ?? url;
    final t = VideoPlatforms.detect(clean);
    if (_s.failLinkChecks) {
      return VideoInfo(url: clean, platform: t.platform, kind: t.kind, playable: t.playable, postLink: t.postLink, checked: false);
    }
    final yt = t.platform == 'YouTube' && t.id != null ? 'https://img.youtube.com/vi/${t.id}/hqdefault.jpg' : null;
    return VideoInfo(
      url: clean,
      platform: t.platform,
      kind: t.kind,
      title: t.platform == 'Website' ? null : 'Demo ${VideoTarget.kindLabel(t.kind).toLowerCase()} on ${t.platform}',
      thumbnailUrl: yt,
      playable: t.playable,
      postLink: t.postLink,
      maybePrivate: t.platform == 'Facebook' && !t.postLink,
    );
  }

  /// Splits off the new photos that "fail" ([DemoStore.failPhotoUploads]).
  (List<PhotoSlot>, List<String>) _upload(List<PhotoSlot> slots) {
    final kept = <PhotoSlot>[];
    final failed = <String>[];
    for (final s in slots) {
      if (s.isNew && _s.failPhotoUploads > 0) {
        _s.failPhotoUploads--;
        failed.add(s.localPath!);
      } else {
        kept.add(s);
      }
    }
    return (kept, failed);
  }

  Never _photoFailure(String savedAs, String id, List<String> failed) => throw PhotoUploadFailure(
        '$savedAs, but ${failed.length == 1 ? '1 photo did not upload' : '${failed.length} photos did not upload'} '
        '(${AppException.offlineMessage}). Tap Retry on the photo or save again.',
        eventId: id,
        failedPaths: failed,
      );

  List<EventPhoto> _photosFrom(String eventId, List<PhotoSlot> slots) {
    final max = _s.limits.maxPhotos;
    final added = slots.where((s) => s.isNew).length;
    // CR-08.1.3: existing photos stay when the limit was lowered.
    if (added > 0 && slots.length > max) throw AppException('An event can have at most $max photos.');
    var i = 0;
    return [
      for (final s in slots)
        s.existing ??
            EventPhoto(
              id: _s.newId('ph'),
              eventId: eventId,
              // CR-04.2.3 – a duplicated photo is its own copy.
              fullPath: s.copyOf?.fullPath ?? s.localPath!,
              thumbPath: s.copyOf?.thumbPath ?? s.localPath!,
              width: s.copyOf?.width,
              height: s.copyOf?.height,
              sortOrder: i++,
            ),
    ];
  }

  @override
  Future<String> createDraft(EventDraft d, {void Function(String step)? onProgress}) async {
    onProgress?.call('Saving event…');
    await _s.latency(600);
    if (!_canManage(d.organizerId)) {
      throw const AppException('You can only create events for your own organizer.');
    }
    _validate(d, live: false);
    final id = _s.newId('ev');
    final o = _s.organizers.firstWhere((x) => x.id == d.organizerId);
    final c = _s.categories.firstWhere((x) => x.id == d.categoryId);
    final (slots, failed) = _upload(d.photos);
    final photos = _photosFrom(id, slots);
    final now = DateTime.now().toUtc();
    _s.events[id] = EventItem.fromJson({
      ...EventItem(
        id: id,
        organizerId: o.id,
        organizerName: o.name,
        organizerType: o.type,
        categoryId: c.id,
        categoryName: c.name,
        title: '',
        venue: '',
        descriptionMd: '',
        startsAt: d.startsAt.toUtc(),
        status: EventStatus.draft,
        createdAt: now,
        updatedAt: now,
      ).toJson(),
      ..._fields(d, id, photos, null),
    });
    _s.interests[id] = {};
    _s.notify('events');
    if (failed.isNotEmpty) _photoFailure('The event was saved as a draft', id, failed);
    return id;
  }

  @override
  Future<void> updateEvent(EventItem original, EventDraft d, {void Function(String step)? onProgress}) async {
    onProgress?.call('Saving changes…');
    await _s.latency(600);
    if (!_canManage(original.organizerId)) {
      throw const AppException('You can only change events of your own organizer.');
    }
    final old = _s.events[original.id];
    if (old == null) throw const AppException('This event is no longer available.');
    final datesChanged = old.startsAt != d.startsAt.toUtc() || old.endsAt != d.endsAt?.toUtc();
    _validate(d, live: old.status == EventStatus.published || old.status == EventStatus.postponed,
        datesChanged: datesChanged);
    final c = _s.categories.firstWhere((x) => x.id == d.categoryId);
    final (slots, failed) = _upload(d.photos);
    final photos = _photosFrom(original.id, slots);
    _s.events[original.id] = EventItem.fromJson({
      ...old.toJson(),
      'category_id': c.id,
      'category_name': c.name,
      ..._fields(d, original.id, photos, old),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    _s.notices.eventChanged(old, _s.events[original.id]!, _s.currentProfile?.id);
    _s.notify('events');
    if (failed.isNotEmpty) _photoFailure('Your changes were saved', original.id, failed);
  }

  void _setStatus(String id, EventStatus status, {String? note, DateTime? start, DateTime? end}) {
    final e = _s.events[id]!;
    _s.events[id] = EventItem.fromJson({
      ...e.toJson(),
      'status': status.db,
      'status_note': ?note,
      if (start != null) 'starts_at': start.toUtc().toIso8601String(),
      if (start != null) 'ends_at': end?.toUtc().toIso8601String(),
      if (status == EventStatus.published && e.publishedAt == null)
        'published_at': DateTime.now().toUtc().toIso8601String(),
      // Publishing again clears the unpublish note (CR-05.2.4).
      if (status != EventStatus.draft) 'unpublish_reason': null,
    });
    // CR-05.1.7 – the kept numbers.
    if (status == EventStatus.published && e.publishedAt == null) _s.count('published', organizer: e.organizerId);
    if (status == EventStatus.cancelled) _s.count('cancelled', organizer: e.organizerId);
    if (status == EventStatus.postponed) _s.count('postponed', organizer: e.organizerId);
    _s.notices.eventChanged(e, _s.events[id]!, _s.currentProfile?.id);
    _s.notify('events');
  }

  EventItem _managed(String id) {
    final e = _s.events[id];
    if (e == null) throw const AppException('This event is no longer available.');
    if (!_canManage(e.organizerId)) {
      throw const AppException('You can only change events of your own organizer.');
    }
    return e;
  }

  @override
  Future<void> publish(String eventId) async {
    await _s.latency();
    final e = _managed(eventId);
    if (e.status != EventStatus.draft) throw const AppException('Only drafts can be published.');
    if (e.title.length < 5) throw const AppException('The title needs at least 5 characters.');
    if (e.venue.length < 3) throw const AppException('The venue needs at least 3 characters.');
    if (e.descriptionText.runes.length < 20) throw const AppException('The description needs at least 20 characters.');
    _checkWindow(e.startsAt);
    _setStatus(eventId, EventStatus.published);
  }

  @override
  Future<void> cancel(String eventId, String note) async {
    await _s.latency();
    final e = _managed(eventId);
    if (e.status != EventStatus.published && e.status != EventStatus.postponed) {
      throw const AppException('Only published or postponed events can be cancelled.');
    }
    if (note.trim().length < 3) throw const AppException('Give a short reason (3–300 characters).');
    _setStatus(eventId, EventStatus.cancelled, note: note.trim());
  }

  @override
  Future<void> postpone(String eventId, DateTime startsAt, DateTime? endsAt, String note) async {
    await _s.latency();
    final e = _managed(eventId);
    if (e.status != EventStatus.published && e.status != EventStatus.postponed) {
      throw const AppException('Only published events can be postponed.');
    }
    if (note.trim().length < 3) throw const AppException('Give a short reason (3–300 characters).');
    _checkWindow(startsAt);
    // CR-01.2.9.
    if (e.registrationClosesAt != null && startsAt.isBefore(e.registrationClosesAt!)) {
      throw const AppException('Move the registration deadline first.');
    }
    if (endsAt != null && endsAt.difference(startsAt) > AppRules.maxDuration) {
      throw const AppException('An event can last at most 7 days.');
    }
    _setStatus(eventId, EventStatus.postponed, note: note.trim(), start: startsAt, end: endsAt);
  }

  @override
  Future<void> deleteEvent(EventItem event) async {
    await _s.latency();
    final e = _managed(event.id);
    if (!e.hasEnded) _s.notices.eventDeleted(_s.eventFor(e.id), _s.currentProfile?.id);
    _keepRatings(e);
    _s.events.remove(event.id);
    _s.feedback.remove(event.id);
    _s.messages.remove(event.id);
    _s.interests.remove(event.id);
    _s.reports.removeWhere((r) => r.eventId == event.id);
    _s.notify('events');
  }

  // ── People ───────────────────────────────────────────────────────────

  @override
  Future<bool> toggleInterest(String eventId) async {
    await _s.latency(200);
    final me = _me;
    final e = _s.events[eventId];
    if (e == null || e.status == EventStatus.draft) {
      throw const AppException('This event is no longer available.');
    }
    if (e.status == EventStatus.cancelled) throw const AppException('This event was cancelled.');
    if (e.hasEnded) throw const AppException('This event has ended.');
    final marks = _s.interests.putIfAbsent(eventId, () => {});
    final on = marks.remove(me.id) == null;
    if (on) marks[me.id] = DateTime.now().toUtc();
    _s.notify('events');
    return on;
  }

  @override
  Future<List<EventItem>> interestedEvents() async {
    await _s.latency();
    final me = _me.id;
    return _all.where((e) => (_s.interests[e.id]?.containsKey(me) ?? false) && !e.hasEnded).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<void> report(String eventId, ReportReason reason, String? details) async {
    await _s.latency();
    final me = _me;
    if (_s.reports.any((r) => r.eventId == eventId && r.reporterId == me.id && r.status.isPending)) {
      throw const AppException('You have already reported this event. A Super Admin will review it.');
    }
    _s.reports.add(ReportRecord(
      id: _s.newId('rep'),
      eventId: eventId,
      reporterId: me.id,
      reason: reason,
      details: (details ?? '').trim().isEmpty ? null : details!.trim(),
      createdAt: DateTime.now().toUtc(),
    ));
    final e = _s.events[eventId];
    if (e != null) _s.notices.reported(e, me.id, reason.label.toLowerCase());
    _s.count('reports', organizer: e?.organizerId ?? '-');
    _s.notify('reports');
  }

  @override
  Future<InsightsSummary> insights() async {
    await _s.latency();
    final now = DateTime.now().toUtc();
    final counted = _all.where((e) => _counted(e, now)).toList();
    final follows = _s.notices.follows[_me.id] ?? Follows.none;
    final byCat = <String, (String, int)>{};
    for (final e in counted) {
      final c = byCat[e.categoryId];
      byCat[e.categoryId] = (e.categoryName, (c?.$2 ?? 0) + 1);
    }
    final rows = [
      for (final x in byCat.entries) InsightRow(categoryId: x.key, categoryName: x.value.$1, count: x.value.$2),
    ]..sort((a, b) => b.count != a.count ? b.count.compareTo(a.count) : a.categoryName.compareTo(b.categoryName));
    return InsightsSummary(
      total: counted.length,
      registrationOpen: counted.where((e) => e.registrationState(now) == RegistrationState.open).length,
      following: follows.isEmpty
          ? null
          : counted
              .where((e) => follows.organizers.contains(e.organizerId) || follows.categories.contains(e.categoryId))
              .length,
      categories: rows,
    );
  }

  /// CR-07.3.1 – published or postponed and not ended.
  bool _counted(EventItem e, DateTime now) =>
      (e.status == EventStatus.published || e.status == EventStatus.postponed) && !e.endsEffective.isBefore(now);

  @override
  Future<List<EventItem>> insightEvents(
    InsightList list, {
    String? categoryId,
    Set<String> followedOrganizers = const {},
    Set<String> followedCategories = const {},
    int offset = 0,
    int limit = 15,
  }) async {
    await _s.latency(200);
    final now = DateTime.now().toUtc();
    final out = _all.where((e) {
      if (!_counted(e, now)) return false;
      return switch (list) {
        InsightList.all => true,
        InsightList.registrationOpen => e.registrationState(now) == RegistrationState.open,
        InsightList.following =>
          followedOrganizers.contains(e.organizerId) || followedCategories.contains(e.categoryId),
        InsightList.category => e.categoryId == categoryId,
      };
    }).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return out.skip(offset).take(limit).toList();
  }

  @override
  Future<UpcomingCounts> upcomingCounts() async {
    await _s.latency(150);
    final orgs = <String, int>{}, cats = <String, int>{};
    for (final e in _s.events.values) {
      if ((e.status == EventStatus.published || e.status == EventStatus.postponed) && !e.hasEnded) {
        orgs[e.organizerId] = (orgs[e.organizerId] ?? 0) + 1;
        cats[e.categoryId] = (cats[e.categoryId] ?? 0) + 1;
      }
    }
    return UpcomingCounts(organizers: orgs, categories: cats);
  }

  @override
  Future<List<ReportItem>> openReports() async {
    await _s.latency();
    if (!(_s.currentProfile?.isSuperAdmin ?? false)) {
      throw const AppException('Only Super Admins can see reports.');
    }
    final open = _s.reports.where((r) => r.status.isPending).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return [
      for (final r in open)
        if (_s.events[r.eventId] case final e?)
          ReportItem(
            reportId: r.id,
            eventId: r.eventId,
            eventTitle: e.title,
            organizerName: e.organizerName,
            reason: r.reason,
            details: r.details,
            status: r.status,
            adminResponse: r.adminResponse,
            reporterName: _s.profileById(r.reporterId)?.fullName,
            createdAt: r.createdAt,
            openCount: open.where((x) => x.eventId == r.eventId).length,
          ),
    ];
  }

  @override
  Future<void> reviewReport(String reportId, ReportStatus status) async {
    await _s.latency();
    if (!(_s.currentProfile?.isSuperAdmin ?? false)) throw const AppException('Only Super Admins can review reports.');
    for (final r in _s.reports) {
      if (r.id == reportId) {
        r.status = status;
        // CR-20.4 – the organizer's Admins get the outcome.
        final e = _s.events[r.eventId];
        _s.count('reports_${status.db}', organizer: e?.organizerId ?? '-');
        if (e != null) _s.notices.reportOutcome(e, status.label);
      }
    }
    _s.notify('reports');
  }

  @override
  Future<List<ReportItem>> myOrganizerReports() async {
    await _s.latency();
    final org = _s.currentProfile?.organizerId;
    if (org == null) throw const AppException("Only an organizer's admins can see its reports.");
    final mine = [
      for (final r in _s.reports)
        if (_s.events[r.eventId] case final e? when e.organizerId == org) (r, e),
    ]..sort((a, b) {
        if (a.$1.status.isPending != b.$1.status.isPending) return a.$1.status.isPending ? -1 : 1;
        return b.$1.createdAt.compareTo(a.$1.createdAt);
      });
    return [
      for (final (r, e) in mine)
        // CR-20.2 – never the reporter's name or email.
        ReportItem(
          reportId: r.id,
          eventId: e.id,
          eventTitle: e.title,
          organizerName: e.organizerName,
          reason: r.reason,
          details: r.details,
          createdAt: r.createdAt,
          status: r.status,
          adminResponse: r.adminResponse,
          adminRespondedAt: r.adminRespondedAt,
        ),
    ];
  }

  @override
  Future<void> respondToReport(String reportId, String response, {required bool markFixed}) async {
    await _s.latency();
    final org = _s.currentProfile?.organizerId;
    final r = _s.reports.firstWhere((x) => x.id == reportId, orElse: () => throw const AppException('This report no longer exists.'));
    if (org == null || _s.events[r.eventId]?.organizerId != org) {
      throw const AppException("Only this organizer's admins can respond.");
    }
    if (!r.status.isPending) throw const AppException('This report was already reviewed.');
    if (response.trim().length > 300) throw const AppException('The note can have at most 300 characters.');
    if (response.trim().isNotEmpty) {
      r.adminResponse = response.trim();
      r.adminRespondedAt = DateTime.now().toUtc();
    }
    if (markFixed) r.status = ReportStatus.organizerFixed;
    _s.notify('reports');
  }

  // ── Phase 3 (the database rules of migrations 24–25, in memory) ──────

  /// CR-03.6.3 – ratings become numbers when the event is deleted.
  void _keepRatings(EventItem e) {
    final list = _s.feedback[e.id]?.values ?? const <FeedbackRecord>[];
    if (list.isEmpty) return;
    final sum = list.fold<int>(0, (a, f) => a + f.stars);
    final ended = e.endsEffective;
    _s.count('rating_sum', organizer: e.organizerId, by: sum, day: ended);
    _s.count('rating_count', organizer: e.organizerId, by: list.length, day: ended);
    final w = DhakaTime.wall(ended);
    final key = '${w.year}-${w.month.toString().padLeft(2, '0')}|${e.organizerId}';
    final old = _s.keptRatings[key] ?? (0, 0);
    _s.keptRatings[key] = (old.$1 + sum, old.$2 + list.length);
  }

  @override
  Future<FeedbackState> feedbackState(String eventId) async {
    await _s.latency(150);
    final e = _s.events[eventId];
    final me = _s.currentProfile;
    if (e == null || e.status == EventStatus.draft || me == null) return FeedbackState.gone;
    if (e.status == EventStatus.cancelled) return FeedbackState.cancelled;
    if (!e.hasEnded) return FeedbackState.notEnded;
    if (!(_s.interests[eventId]?.containsKey(me.id) ?? false)) return FeedbackState.notInterested;
    return FeedbackState.open;
  }

  @override
  Future<MyFeedback?> myFeedback(String eventId) async {
    final f = _s.feedback[eventId]?[_s.currentProfile?.id];
    return f == null ? null : MyFeedback(stars: f.stars, comment: f.comment);
  }

  @override
  Future<void> rateEvent(String eventId, int stars, String? comment) async {
    await _s.latency();
    switch (await feedbackState(eventId)) {
      case FeedbackState.cancelled:
        throw const AppException("Cancelled events don't ask for feedback.");
      case FeedbackState.notEnded:
        throw const AppException('You can rate the event after it ends.');
      case FeedbackState.notInterested:
        throw const AppException('Only people who marked this event Interested can rate it.');
      case FeedbackState.gone:
        throw const AppException('This event is no longer available.');
      case FeedbackState.open:
    }
    if (stars < 1 || stars > 5) throw const AppException('Choose 1 to 5 stars.');
    final text = (comment ?? '').trim();
    if (text.length > 200) throw const AppException('A comment can have at most 200 characters.');
    final mine = _s.feedback.putIfAbsent(eventId, () => {});
    final old = mine[_me.id];
    if (old == null) {
      mine[_me.id] = FeedbackRecord(id: _s.newId('fb'), stars: stars, comment: text.isEmpty ? null : text,
          createdAt: DateTime.now().toUtc());
    } else {
      if (old.comment != (text.isEmpty ? null : text)) old.hidden = false;
      old
        ..stars = stars
        ..comment = text.isEmpty ? null : text;
    }
    _s.notify('feedback');
  }

  @override
  Future<FeedbackSummary> feedbackSummary(String eventId) async {
    await _s.latency();
    final e = _s.events[eventId];
    if (e == null || !_canManage(e.organizerId)) {
      throw const AppException("Only the organizer's Admins and Super Admins can see feedback.");
    }
    final all = (_s.feedback[eventId]?.values.toList() ?? <FeedbackRecord>[])
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final withText = all.where((f) => f.comment != null).toList();
    return FeedbackSummary(
      average: all.isEmpty ? null : double.parse((all.fold<int>(0, (a, f) => a + f.stars) / all.length).toStringAsFixed(1)),
      count: all.length,
      comments: [
        for (var i = 0; i < withText.length; i++)
          FeedbackComment(id: withText[i].id, number: i + 1, comment: withText[i].comment!,
              createdAt: withText[i].createdAt, hidden: withText[i].hidden),
      ],
    );
  }

  (String, FeedbackRecord) _findFeedback(String id) {
    for (final MapEntry(key: eventId, value: people) in _s.feedback.entries) {
      for (final f in people.values) {
        if (f.id == id && f.comment != null) return (eventId, f);
      }
    }
    throw const AppException('This comment no longer exists.');
  }

  @override
  Future<void> hideFeedback(String feedbackId, bool hidden) async {
    await _s.latency();
    final (eventId, f) = _findFeedback(feedbackId);
    final e = _s.events[eventId]!;
    final me = _s.currentProfile;
    if (me == null || !me.isAdmin || me.organizerId != e.organizerId) {
      throw const AppException("Only the organizer's Admins can hide comments.");
    }
    f.hidden = hidden;
    _s.log(hidden ? 'feedback.hidden' : 'feedback.shown', e.title);
    _s.notify('feedback');
  }

  @override
  Future<void> deleteFeedback(String feedbackId) async {
    await _s.latency();
    if (!(_s.currentProfile?.isSuperAdmin ?? false)) throw const AppException('Only Super Admins can delete comments.');
    final (eventId, f) = _findFeedback(feedbackId);
    f
      ..comment = null
      ..hidden = false;
    _s.log('feedback.deleted', _s.events[eventId]?.title ?? '');
    _s.notify('feedback');
  }

  @override
  Future<List<EventMessage>> eventMessages(String eventId) async {
    await _s.latency(150);
    final e = _s.events[eventId];
    if (e == null || !_canManage(e.organizerId)) return const [];
    return [...?_s.messages[eventId]];
  }

  @override
  Future<void> sendEventMessage(String eventId, String body) async {
    await _s.latency();
    final e = _s.events[eventId];
    if (e == null || !_canManage(e.organizerId)) {
      throw const AppException("Only the organizer's Admins and Super Admins can message interested people.");
    }
    if (e.status != EventStatus.published && e.status != EventStatus.postponed) {
      throw const AppException('Messages can be sent only for published or postponed events.');
    }
    final text = body.trim();
    if (text.isEmpty || text.length > 300) throw const AppException('Write a message of 1–300 characters.');
    final today = DhakaTime.startOfToday();
    final list = _s.messages.putIfAbsent(eventId, () => []);
    if (list.where((m) => !m.createdAt.isBefore(today)).length >= 3) {
      throw const AppException('An event can have at most 3 messages per day. Try again tomorrow.');
    }
    list.insert(0, EventMessage(id: _s.newId('msg'), body: text, createdAt: DateTime.now().toUtc(),
        senderName: _s.currentProfile?.fullName));
    _s.count('messages', organizer: e.organizerId);
    _s.log('event.message', e.title, {'message': text});
    _s.notices.organizerMessage(_s.eventFor(eventId), text);
    _s.notify('events');
  }

  @override
  Future<void> unpublish(String eventId, String reason) async {
    await _s.latency();
    if (!(_s.currentProfile?.isSuperAdmin ?? false)) throw const AppException('Only Super Admins can unpublish events.');
    final e = _s.events[eventId];
    if (e == null || (e.status != EventStatus.published && e.status != EventStatus.postponed)) {
      throw const AppException('Only published or postponed events can be unpublished.');
    }
    final r = reason.trim();
    if (r.length < 3 || r.length > 300) throw const AppException('Give a short reason (3–300 characters).');
    _s.events[eventId] = e.copyWith(status: EventStatus.draft, unpublishReason: r);
    for (final rep in _s.reports) {
      if (rep.eventId == eventId && rep.status.isPending) {
        rep.status = ReportStatus.unpublished;
        _s.count('reports_unpublished', organizer: e.organizerId);
      }
    }
    _s.log('event.unpublished', e.title, {'reason': r});
    _s.notices.unpublished(e, r);
    _s.notify('events');
    _s.notify('reports');
  }

  @override
  Future<ClubDashboard> clubDashboard(String organizerId) async {
    await _s.latency(200);
    if (!_canManage(organizerId)) throw const AppException("Only the organizer's Admins and Super Admins can see this.");
    final now = DateTime.now().toUtc();
    final mine = _all.where((e) => e.organizerId == organizerId).toList();
    final idle = Duration(days: _s.bag['draftIdleDays'] as int? ?? 60);
    DateTime? next;
    var rule = DraftRule.idle;
    for (final d in mine.where((e) => e.isDraft)) {
      final byEnd = d.endsEffective.add(const Duration(hours: 24));
      final byIdle = (d.updatedAt ?? d.createdAt ?? now).add(idle);
      final at = byEnd.isBefore(byIdle) ? byEnd : byIdle;
      if (next == null || at.isBefore(next)) {
        next = at;
        rule = byEnd.isBefore(byIdle) || byEnd == byIdle ? DraftRule.end : DraftRule.idle;
      }
    }
    var sum = 0, count = 0;
    final ratings = <String, (double, int)>{};
    for (final e in mine) {
      final list = _s.feedback[e.id]?.values ?? const <FeedbackRecord>[];
      if (list.isEmpty) continue;
      final s = list.fold<int>(0, (a, f) => a + f.stars);
      ratings[e.id] = (double.parse((s / list.length).toStringAsFixed(1)), list.length);
      if (!e.endsEffective.isBefore(now.subtract(const Duration(days: 30)))) {
        sum += s;
        count += list.length;
      }
    }
    final from = DhakaTime.wall(now.subtract(const Duration(days: 29)));
    for (final MapEntry(:key, :value) in _s.stats.entries) {
      final parts = key.split('|');
      if (parts[1] != organizerId) continue;
      final day = DateTime.parse(parts[0]);
      if (day.isBefore(DateTime(from.year, from.month, from.day))) continue;
      if (parts[2] == 'rating_sum') sum += value;
      if (parts[2] == 'rating_count') count += value;
    }
    return ClubDashboard(
      upcoming: mine.where((e) => (e.status == EventStatus.published || e.isPostponed) && !e.hasEnded).length,
      drafts: mine.where((e) => e.isDraft).length,
      reports: _s.reports.where((r) => r.status.isPending && _s.events[r.eventId]?.organizerId == organizerId).length,
      ratingSum: sum,
      ratingCount: count,
      nextDraftDeletion: next,
      nextDraftRule: rule,
      eventRatings: ratings,
    );
  }

  @override
  Future<List<EventItem>> attentionEvents({required bool drafts}) async {
    await _s.latency(150);
    final now = DateTime.now().toUtc();
    return _all
        .where((e) => drafts
            ? e.isDraft && _canManage(e.organizerId)
            : (e.status == EventStatus.published || e.isPostponed) &&
                e.startsAt.isAfter(now) &&
                !e.startsAt.isAfter(now.add(const Duration(hours: 24))))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<List<EventItem>> registrationClosingSoon() async {
    await _s.latency(150);
    final now = DateTime.now().toUtc();
    final list = _all
        .where((e) =>
            (e.status == EventStatus.published || e.isPostponed) &&
            e.registrationState(now) == RegistrationState.open &&
            e.registrationClosesAt != null &&
            !e.registrationClosesAt!.isAfter(now.add(const Duration(days: 3))))
        .toList()
      ..sort((a, b) => a.registrationClosesAt!.compareTo(b.registrationClosesAt!));
    return list.take(10).toList();
  }

  @override
  String photoUrl(String path) => path;

  @override
  Stream<String> changes() => _s.changes.where((t) => t == 'events').map((_) => '*');

  @override
  Future<void> startLive() async {}

  @override
  Future<void> stopLive() async {}
}
