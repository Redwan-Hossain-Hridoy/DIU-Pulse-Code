import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/services/photo_processor.dart';
import '../../core/services/photo_saver.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/links.dart';
import '../../core/utils/video_platforms.dart';
import '../models/engagement.dart';
import '../models/event.dart';
import '../repositories/event_repository.dart';
import 'guard.dart';

class SupabaseEventRepository implements EventRepository {
  SupabaseEventRepository(this._db);

  final SupabaseClient _db;
  static const _uuid = Uuid();

  StorageFileApi get _bucket => _db.storage.from(AppRules.photoBucket);

  static const _listColumns =
      'id, organizer_id, organizer_name, organizer_type, category_id, category_name, title, venue, '
      'starts_at, ends_at, status, status_note, published_at, created_at, '
      'updated_at, thumb_path, is_interested, video_url, registration_url, registration_opens_at, '
      'registration_closes_at, card_date_mode, card_date_text, video_platform, video_kind, video_cover_path, '
      'video_cover_source, video_playable, photo_count, unpublish_reason';

  List<EventItem> _rows(List<dynamic> rows) =>
      [for (final r in rows) EventItem.fromJson(Map<String, dynamic>.from(r as Map))];

  // ── Reading ──────────────────────────────────────────────────────────

  @override
  Future<List<EventItem>> feedPage(FeedQuery q, {int offset = 0, int limit = 15, EventItem? after}) =>
      guardRead(() async {
        var f = _db.from('feed_events').select(_listColumns);
        if (!q.includeDrafts) f = f.neq('status', 'draft');
        f = f.gte('ends_effective', DateTime.now().toUtc().toIso8601String());
        if (q.organizerId != null) f = f.eq('organizer_id', q.organizerId!);
        if (q.categoryId != null) f = f.eq('category_id', q.categoryId!);
        if (q.registrationOpen) {
          // CR-01.2.6 – registration open now (cancelled events have none).
          final now = DateTime.now().toUtc().toIso8601String();
          f = f
              .not('registration_closes_at', 'is', null)
              .gt('registration_closes_at', now)
              .or('registration_opens_at.is.null,registration_opens_at.lte.$now')
              .neq('status', 'cancelled');
        }
        final s = q.search.trim().replaceAll(RegExp(r'[,()%*\\]'), ' ');
        if (s.isNotEmpty) f = f.or('title.ilike.%$s%,venue.ilike.%$s%,organizer_name.ilike.%$s%');
        // CR-26.3.2 – keyset paging: the next page starts after the last
        // card shown (same order as below), so new events never shift it.
        if (after != null) {
          final id = after.id;
          switch (q.sort) {
            case FeedSort.soonest:
              final t = after.startsAt.toUtc().toIso8601String();
              f = f.or('starts_at.gt.$t,and(starts_at.eq.$t,id.gt.$id)');
            case FeedSort.newest:
              final p = after.publishedAt?.toUtc().toIso8601String();
              f = p == null
                  ? f.isFilter('published_at', null).gt('id', id)
                  : f.or('published_at.lt.$p,published_at.is.null,and(published_at.eq.$p,id.gt.$id)');
          }
        }
        final ordered = switch (q.sort) {
          FeedSort.soonest => f.order('starts_at', ascending: true).order('id'),
          FeedSort.newest => f.order('published_at', ascending: false, nullsFirst: false).order('id'),
        };
        return _rows(await (after == null ? ordered.range(offset, offset + limit - 1) : ordered.limit(limit)));
      });

  @override
  Future<List<EventItem>> happeningToday() => guardRead(() async {
        final start = DhakaTime.startOfToday();
        final end = start.add(const Duration(days: 1));
        final rows = await _db
            .from('feed_events')
            .select(_listColumns)
            .neq('status', 'draft')
            .lt('starts_at', end.toIso8601String())
            .gte('ends_effective', DateTime.now().toUtc().toIso8601String())
            .order('starts_at')
            .limit(20);
        return _rows(rows);
      });

  @override
  Future<EventItem?> getEvent(String id) => guardRead(() async {
        final row = await _db.from('feed_events').select('*').eq('id', id).maybeSingle();
        if (row == null) return null;
        final photos = await _db
            .from('event_photos')
            .select('id, event_id, full_path, thumb_path, width, height, sort_order')
            .eq('event_id', id)
            .order('sort_order')
            .order('created_at');
        return EventItem.fromJson({...row, 'photos': photos});
      });

  @override
  Future<List<EventItem>> calendarRange(DateTime fromUtc, DateTime toUtc) => guardRead(() async {
        final rows = await _db
            .from('feed_events')
            .select(_listColumns)
            .neq('status', 'draft')
            .lt('starts_at', toUtc.toIso8601String())
            .gte('ends_effective', fromUtc.toIso8601String())
            .order('starts_at')
            .limit(500);
        return _rows(rows);
      });

  @override
  Future<List<EventItem>> organizerEvents(String organizerId) => guardRead(() async {
        final rows = await _db
            .from('feed_events')
            .select(_listColumns)
            .eq('organizer_id', organizerId)
            .order('starts_at', ascending: true)
            .limit(200);
        return _rows(rows);
      });

  // ── Writing ──────────────────────────────────────────────────────────

  @override
  Future<String> createDraft(EventDraft d, {void Function(String step)? onProgress}) => guard(() async {
        onProgress?.call('Saving event…');
        final row = await _db.from('events').insert(d.toRow()).select('id').single();
        final id = row['id'] as String;
        try {
          await _syncPhotos(id, d.organizerId, const [], d.photos, onProgress, savedAs: 'The event was saved as a draft');
        } finally {
          await _syncCover(id, d.organizerId, null, d, onProgress);
        }
        return id;
      }, timeout: const Duration(minutes: 3));

  @override
  Future<void> updateEvent(EventItem original, EventDraft d, {void Function(String step)? onProgress}) =>
      guard(() async {
        onProgress?.call('Saving changes…');
        await _db.from('events').update(d.toRow(includeOrganizer: false)).eq('id', original.id);
        try {
          await _syncPhotos(original.id, original.organizerId, original.photos, d.photos, onProgress,
              savedAs: 'Your changes were saved');
        } finally {
          await _syncCover(original.id, original.organizerId, original, d, onProgress);
        }
      }, timeout: const Duration(minutes: 3));

  /// Upload new photos, delete removed ones (Storage API, spec 7.3), store
  /// order. A photo that fails does not stop the others; the photos already
  /// uploaded are kept and the failed ones are reported (CR-08.2.5, CR-09.2.4).
  Future<void> _syncPhotos(
    String eventId,
    String organizerId,
    List<EventPhoto> before,
    List<PhotoSlot> after,
    void Function(String step)? onProgress, {
    required String savedAs,
  }) async {
    final failed = <String>[];
    AppException? firstError;
    try {
      final keep = {for (final s in after) if (s.existing != null) s.existing!.id};
      final removed = before.where((p) => !keep.contains(p.id)).toList();
      if (removed.isNotEmpty) {
        await _db.from('event_photos').delete().inFilter('id', removed.map((p) => p.id).toList());
        await _bucket.remove([for (final p in removed) ...[p.fullPath, p.thumbPath]]);
      }
      var order = 0;
      var newIndex = 0;
      final newCount = after.where((s) => s.isNew).length;
      for (final slot in after) {
        if (slot.existing != null) {
          if (slot.existing!.sortOrder != order) {
            await _db.from('event_photos').update({'sort_order': order}).eq('id', slot.existing!.id);
          }
          order++;
          continue;
        }
        newIndex++;
        try {
          if (slot.copyOf != null) {
            await _copyPhoto(eventId, organizerId, slot.copyOf!, order, newIndex, newCount, onProgress);
            order++;
            continue;
          }
          await _uploadPhoto(eventId, organizerId, slot.localPath!, order, newIndex, newCount, onProgress);
          order++;
        } catch (e) {
          failed.add(slot.localPath!);
          firstError ??= AppException.from(e);
        }
      }
    } catch (e) {
      // Removing or re-ordering failed: every new photo still counts as not uploaded.
      firstError ??= AppException.from(e);
      for (final s in after) {
        if (s.isNew && !failed.contains(s.localPath)) failed.add(s.localPath!);
      }
    }
    if (firstError != null) {
      final n = failed.length;
      final what = n == 0
          ? 'the photo order could not be saved'
          : (n == 1 ? '1 photo did not upload' : '$n photos did not upload');
      throw PhotoUploadFailure(
        '$savedAs, but $what (${firstError.message}). Tap Retry on the photo or save again.',
        eventId: eventId,
        failedPaths: failed,
      );
    }
  }

  /// CR-10.3 – stores the video cover chosen in the form: the automatic
  /// picture copied into storage (960 px WebP, at most 100 KB), an event
  /// photo (its file is reused) or a picked picture. At most one cover file
  /// per event; the old one is deleted (CR-10.3.4). A picture that cannot be
  /// copied leaves the standard card – saving never fails because of it.
  Future<void> _syncCover(
    String eventId,
    String organizerId,
    EventItem? before,
    EventDraft d,
    void Function(String step)? onProgress,
  ) async {
    final choice = d.cover;
    final hasVideo = (d.videoUrl ?? '').trim().isNotEmpty;
    if (choice == null && hasVideo) return;
    final old = before?.videoCoverPath;
    final oldOwnFile = old != null && before!.videoCoverSource != VideoCoverSource.photo;
    String? path;
    var source = choice?.source ?? VideoCoverSource.auto;
    try {
      if (hasVideo && choice != null) {
        switch (choice.source) {
          case VideoCoverSource.auto when choice.copyPath != null:
            onProgress?.call('Copying the video picture…');
            path = '$organizerId/$eventId/cover_${_uuid.v4()}.webp';
            await _bucket.copy(choice.copyPath!, path);
          case VideoCoverSource.auto:
            final thumb = choice.thumbnailUrl;
            if (thumb != null && LinkRules.isSafe(thumb)) {
              onProgress?.call('Saving the video picture…');
              path = await _uploadCover(eventId, organizerId, await PhotoSaver.download(thumb));
            }
          case VideoCoverSource.photo:
            final rows = await _db
                .from('event_photos')
                .select('full_path')
                .eq('event_id', eventId)
                .order('sort_order')
                .order('created_at');
            final i = choice.photoIndex ?? 0;
            path = i < rows.length ? rows[i]['full_path'] as String : null;
            if (path == null) source = VideoCoverSource.auto;
          case VideoCoverSource.picked when choice.copyPath != null:
            onProgress?.call('Copying the video cover…');
            path = '$organizerId/$eventId/cover_${_uuid.v4()}.webp';
            await _bucket.copy(choice.copyPath!, path);
          case VideoCoverSource.picked:
            onProgress?.call('Saving the video cover…');
            path = await _uploadCover(eventId, organizerId, await File(choice.localPath!).readAsBytes());
        }
      }
    } catch (_) {
      path = null;
      source = VideoCoverSource.auto;
    }
    await _db.from('events').update({'video_cover_path': path, 'video_cover_source': source.db}).eq('id', eventId);
    if (oldOwnFile && old != path) {
      await _bucket.remove([old]).catchError((_) => <FileObject>[]);
    }
  }

  Future<String> _uploadCover(String eventId, String organizerId, List<int> source) async {
    final cover = await PhotoProcessor.processCover(Uint8List.fromList(source));
    final path = '$organizerId/$eventId/cover_${_uuid.v4()}.webp';
    await _bucket.uploadBinary(path, cover,
        fileOptions: const FileOptions(contentType: 'image/webp', cacheControl: '604800', upsert: false));
    return path;
  }

  @override
  Future<VideoInfo> checkVideoLink(String url) async {
    final clean = LinkRules.clean(url) ?? url;
    try {
      final res = await _db.functions
          .invoke('link-preview', body: {'url': clean})
          .timeout(const Duration(seconds: 7));
      final data = res.data;
      if (res.status != 200 || data is! Map) throw const AppException('preview failed');
      return VideoInfo.fromJson(clean, Map<String, dynamic>.from(data));
    } catch (_) {
      final t = VideoPlatforms.detect(clean);
      return VideoInfo(
        url: clean,
        platform: t.platform,
        kind: t.kind,
        playable: t.playable,
        postLink: t.postLink,
        checked: false,
      );
    }
  }

  /// CR-04.2.3 – a duplicated event gets its own copies of the photos, so
  /// deleting one event never affects the other.
  Future<void> _copyPhoto(
    String eventId,
    String organizerId,
    EventPhoto source,
    int order,
    int index,
    int count,
    void Function(String step)? onProgress,
  ) async {
    onProgress?.call('Copying photo $index of $count…');
    final key = _uuid.v4();
    final fullPath = '$organizerId/$eventId/${key}_full.webp';
    final thumbPath = '$organizerId/$eventId/${key}_thumb.webp';
    final original = await _db.from('event_photos').select('bytes').eq('id', source.id).maybeSingle();
    await _bucket.copy(source.fullPath, fullPath);
    try {
      await _bucket.copy(source.thumbPath, thumbPath);
      await _db.from('event_photos').insert({
        'event_id': eventId,
        'full_path': fullPath,
        'thumb_path': thumbPath,
        'width': source.width,
        'height': source.height,
        'bytes': original?['bytes'] ?? 0,
        'sort_order': order,
      });
    } catch (e) {
      await _bucket.remove([fullPath, thumbPath]).catchError((_) => <FileObject>[]);
      rethrow;
    }
  }

  Future<void> _uploadPhoto(
    String eventId,
    String organizerId,
    String localPath,
    int order,
    int index,
    int count,
    void Function(String step)? onProgress,
  ) async {
    onProgress?.call('Compressing photo $index of $count…');
    final processed = await PhotoProcessor.process(localPath, maxMb: 100);
    final key = _uuid.v4();
    final fullPath = '$organizerId/$eventId/${key}_full.webp';
    final thumbPath = '$organizerId/$eventId/${key}_thumb.webp';
    onProgress?.call('Uploading photo $index of $count…');
    const options = FileOptions(contentType: 'image/webp', cacheControl: '604800', upsert: false);
    await _bucket.uploadBinary(fullPath, processed.full, fileOptions: options);
    try {
      await _bucket.uploadBinary(thumbPath, processed.thumb, fileOptions: options);
      await _db.from('event_photos').insert({
        'event_id': eventId,
        'full_path': fullPath,
        'thumb_path': thumbPath,
        'width': processed.width,
        'height': processed.height,
        'bytes': processed.full.length,
        'sort_order': order,
      });
    } catch (e) {
      // Spec 7.2: if saving fails, remove the uploaded files again.
      await _bucket.remove([fullPath, thumbPath]).catchError((_) => <FileObject>[]);
      rethrow;
    }
  }

  @override
  Future<void> publish(String eventId) => guard(() async {
        await _db.rpc('publish_event', params: {'p_event_id': eventId});
      });

  @override
  Future<void> cancel(String eventId, String note) => guard(() async {
        await _db.rpc('cancel_event', params: {'p_event_id': eventId, 'p_note': note.trim()});
      });

  @override
  Future<void> postpone(String eventId, DateTime startsAt, DateTime? endsAt, String note) => guard(() async {
        await _db.rpc('postpone_event', params: {
          'p_event_id': eventId,
          'p_new_start': startsAt.toUtc().toIso8601String(),
          'p_new_end': endsAt?.toUtc().toIso8601String(),
          'p_note': note.trim(),
        });
      });

  @override
  Future<void> deleteEvent(EventItem event) => guard(() async {
        final photos = await _db.from('event_photos').select('full_path, thumb_path').eq('event_id', event.id);
        final paths = [
          for (final p in photos) ...[p['full_path'] as String, p['thumb_path'] as String],
        ];
        // The video cover goes with the event (CR-10.3.2), unless it is one
        // of the photos.
        final cover = await _db
            .from('events')
            .select('video_cover_path, video_cover_source')
            .eq('id', event.id)
            .maybeSingle();
        if (cover != null && cover['video_cover_path'] != null && cover['video_cover_source'] != 'photo') {
          paths.add(cover['video_cover_path'] as String);
        }
        if (paths.isNotEmpty) await _bucket.remove(paths);
        await _db.from('events').delete().eq('id', event.id);
      });

  // ── People ───────────────────────────────────────────────────────────

  @override
  Future<bool> toggleInterest(String eventId) => guard(() async {
        final res = await _db.rpc('toggle_interest', params: {'p_event_id': eventId});
        return (Map<String, dynamic>.from(res as Map)['interested'] ?? false) as bool;
      });

  @override
  Future<List<EventItem>> interestedEvents() => guardRead(() async {
        final rows = await _db
            .from('feed_events')
            .select(_listColumns)
            .eq('is_interested', true)
            .gte('ends_effective', DateTime.now().toUtc().toIso8601String())
            .order('starts_at');
        return _rows(rows);
      });

  @override
  Future<void> report(String eventId, ReportReason reason, String? details) => guard(() async {
        await _db.rpc('report_event', params: {
          'p_event_id': eventId,
          'p_reason': reason.db,
          'p_details': (details ?? '').trim().isEmpty ? null : details!.trim(),
        });
      });

  @override
  Future<InsightsSummary> insights() => guardRead(() async {
        final rows = await _db.rpc('insights_summary') as List;
        return rows.isEmpty
            ? const InsightsSummary()
            : InsightsSummary.fromJson(Map<String, dynamic>.from(rows.first as Map));
      });

  @override
  Future<List<EventItem>> insightEvents(
    InsightList list, {
    String? categoryId,
    Set<String> followedOrganizers = const {},
    Set<String> followedCategories = const {},
    int offset = 0,
    int limit = 15,
  }) =>
      guardRead(() async {
        final now = DateTime.now().toUtc().toIso8601String();
        var f = _db
            .from('feed_events')
            .select(_listColumns)
            .inFilter('status', ['published', 'postponed'])
            .gte('ends_effective', now);
        switch (list) {
          case InsightList.all:
            break;
          case InsightList.registrationOpen:
            f = f
                .not('registration_closes_at', 'is', null)
                .gt('registration_closes_at', now)
                .or('registration_opens_at.is.null,registration_opens_at.lte.$now');
          case InsightList.following:
            final parts = [
              if (followedOrganizers.isNotEmpty) 'organizer_id.in.(${followedOrganizers.join(',')})',
              if (followedCategories.isNotEmpty) 'category_id.in.(${followedCategories.join(',')})',
            ];
            if (parts.isEmpty) return const <EventItem>[];
            f = f.or(parts.join(','));
          case InsightList.category:
            f = f.eq('category_id', categoryId!);
        }
        return _rows(await f.order('starts_at').order('id').range(offset, offset + limit - 1));
      });

  @override
  Future<UpcomingCounts> upcomingCounts() => guardRead(() async {
        final rows = await _db.rpc('upcoming_event_counts') as List;
        final orgs = <String, int>{}, cats = <String, int>{};
        for (final r in rows) {
          final m = Map<String, dynamic>.from(r as Map);
          final id = m['ref_id'] as String?;
          if (id == null) continue;
          final n = ((m['upcoming'] ?? 0) as num).toInt();
          (m['kind'] == 'organizer' ? orgs : cats)[id] = n;
        }
        return UpcomingCounts(organizers: orgs, categories: cats);
      });

  @override
  Future<List<ReportItem>> openReports() => guardRead(() async {
        final rows = await _db.rpc('open_reports') as List;
        return [for (final r in rows) ReportItem.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> reviewReport(String reportId, ReportStatus status) => guard(() async {
        await _db.rpc('review_report', params: {'p_report_id': reportId, 'p_status': status.db});
      });

  @override
  Future<List<ReportItem>> myOrganizerReports() => guardRead(() async {
        final rows = await _db.rpc('my_organizer_reports') as List;
        return [for (final r in rows) ReportItem.fromJson({...Map<String, dynamic>.from(r as Map), 'organizer_name': ''})];
      });

  @override
  Future<void> respondToReport(String reportId, String response, {required bool markFixed}) => guard(() async {
        await _db.rpc('respond_to_report', params: {
          'p_report_id': reportId,
          'p_response': response.trim().isEmpty ? null : response.trim(),
          'p_mark_fixed': markFixed,
        });
      });

  // ── Phase 3 ──────────────────────────────────────────────────────────

  @override
  Future<FeedbackState> feedbackState(String eventId) =>
      guardRead(() async => FeedbackState.parse(await _db.rpc('feedback_state', params: {'p_event_id': eventId})));

  @override
  Future<MyFeedback?> myFeedback(String eventId) => guardRead(() async {
        final uid = _db.auth.currentUser?.id;
        if (uid == null) return null;
        final row = await _db
            .from('event_feedback')
            .select('stars, comment')
            .eq('event_id', eventId)
            .eq('user_id', uid)
            .maybeSingle();
        return row == null ? null : MyFeedback(stars: (row['stars'] as num).toInt(), comment: row['comment'] as String?);
      });

  @override
  Future<void> rateEvent(String eventId, int stars, String? comment) => guard(() => _db.rpc('rate_event', params: {
        'p_event_id': eventId,
        'p_stars': stars,
        'p_comment': (comment ?? '').trim().isEmpty ? null : comment!.trim(),
      }));

  @override
  Future<FeedbackSummary> feedbackSummary(String eventId) => guardRead(() async => FeedbackSummary.fromJson(
      Map<String, dynamic>.from(await _db.rpc('event_feedback_summary', params: {'p_event_id': eventId}) as Map)));

  @override
  Future<void> hideFeedback(String feedbackId, bool hidden) =>
      guard(() => _db.rpc('hide_feedback', params: {'p_feedback_id': feedbackId, 'p_hidden': hidden}));

  @override
  Future<void> deleteFeedback(String feedbackId) =>
      guard(() => _db.rpc('delete_feedback', params: {'p_feedback_id': feedbackId}));

  @override
  Future<List<EventMessage>> eventMessages(String eventId) => guardRead(() async {
        final rows = await _db
            .from('event_messages')
            .select('id, body, sender_name, created_at')
            .eq('event_id', eventId)
            .order('created_at', ascending: false);
        return [for (final r in rows) EventMessage.fromJson(r)];
      });

  @override
  Future<void> sendEventMessage(String eventId, String body) =>
      guard(() => _db.rpc('send_event_message', params: {'p_event_id': eventId, 'p_body': body.trim()}));

  @override
  Future<void> unpublish(String eventId, String reason) =>
      guard(() => _db.rpc('unpublish_event', params: {'p_event_id': eventId, 'p_reason': reason.trim()}));

  @override
  Future<ClubDashboard> clubDashboard(String organizerId) => guardRead(() async => ClubDashboard.fromJson(
      Map<String, dynamic>.from(await _db.rpc('club_dashboard', params: {'p_organizer_id': organizerId}) as Map)));

  @override
  Future<List<EventItem>> attentionEvents({required bool drafts}) => guardRead(() async {
        final now = DateTime.now().toUtc();
        var q = _db.from('feed_events').select(_listColumns);
        q = drafts
            ? q.eq('status', 'draft')
            : q
                .inFilter('status', ['published', 'postponed'])
                .gt('starts_at', now.toIso8601String())
                .lte('starts_at', now.add(const Duration(hours: 24)).toIso8601String());
        return _rows(await q.order('starts_at').limit(200));
      });

  @override
  Future<List<EventItem>> registrationClosingSoon() => guardRead(() async {
        final now = DateTime.now().toUtc();
        final rows = await _db
            .from('feed_events')
            .select(_listColumns)
            .inFilter('status', ['published', 'postponed'])
            .gt('registration_closes_at', now.toIso8601String())
            .lte('registration_closes_at', now.add(const Duration(days: 3)).toIso8601String())
            .or('registration_opens_at.is.null,registration_opens_at.lte.${now.toIso8601String()}')
            .order('registration_closes_at')
            .limit(10);
        return _rows(rows);
      });

  // ── Helpers ──────────────────────────────────────────────────────────

  @override
  String photoUrl(String path) => _bucket.getPublicUrl(path);

  final _changes = StreamController<String>.broadcast();
  RealtimeChannel? _channel;

  @override
  Stream<String> changes() => _changes.stream;

  /// Realtime applies Row Level Security, so drafts never reach Users. The
  /// message only says *which* event changed; lists then re-read it through
  /// REST so is_interested is always the caller's own (spec 8.1).
  @override
  Future<void> startLive() async {
    if (_channel != null || _db.auth.currentSession == null) return;
    _channel = _db
        .channel('public:events')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'events',
          callback: (payload) {
            final id = (payload.newRecord['id'] ?? payload.oldRecord['id'] ?? '*').toString();
            _changes.add(id);
          },
        )
        .subscribe();
  }

  /// Closed in the background to stay within the concurrent-connection limit.
  @override
  Future<void> stopLive() async {
    final c = _channel;
    _channel = null;
    if (c != null) await _db.removeChannel(c);
  }
}
