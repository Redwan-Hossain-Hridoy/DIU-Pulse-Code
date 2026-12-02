import 'profile.dart';

/// R4.1 lifecycle.
enum EventStatus {
  draft('draft', 'Draft'),
  published('published', 'Published'),
  cancelled('cancelled', 'Cancelled'),
  postponed('postponed', 'Postponed');

  const EventStatus(this.db, this.label);
  final String db;
  final String label;

  static EventStatus parse(String? v) =>
      EventStatus.values.firstWhere((s) => s.db == v, orElse: () => EventStatus.draft);
}

class EventPhoto {
  const EventPhoto({
    required this.id,
    required this.eventId,
    required this.fullPath,
    required this.thumbPath,
    this.width,
    this.height,
    this.sortOrder = 0,
  });

  final String id;
  final String eventId;
  final String fullPath;
  final String thumbPath;
  final int? width;
  final int? height;
  final int sortOrder;

  factory EventPhoto.fromJson(Map<String, dynamic> j) => EventPhoto(
        id: j['id'] as String,
        eventId: j['event_id'] as String,
        fullPath: j['full_path'] as String,
        thumbPath: j['thumb_path'] as String,
        width: j['width'] as int?,
        height: j['height'] as int?,
        sortOrder: (j['sort_order'] ?? 0) as int,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'event_id': eventId,
        'full_path': fullPath,
        'thumb_path': thumbPath,
        'width': width,
        'height': height,
        'sort_order': sortOrder,
      };
}

/// An event as shown in lists and details (row of the `feed_events` view).
/// CR-01.5 – what the event card shows as its date.
enum CardDateMode {
  event('event', 'Event date'),
  registrationDeadline('registration_deadline', 'Registration deadline'),
  custom('custom', 'Write my own');

  const CardDateMode(this.db, this.label);
  final String db;
  final String label;

  static CardDateMode parse(String? v) => values.firstWhere((m) => m.db == v, orElse: () => CardDateMode.event);
}

/// CR-01.2.4 – registration state from the current time.
enum RegistrationState { none, opensSoon, open, closed }

/// CR-10.3.3 – where the video picture comes from.
enum VideoCoverSource {
  auto('auto'),
  photo('photo'),
  picked('picked');

  const VideoCoverSource(this.db);
  final String db;

  static VideoCoverSource parse(String? v) => values.firstWhere((m) => m.db == v, orElse: () => VideoCoverSource.auto);
}

class EventItem {
  const EventItem({
    required this.id,
    required this.organizerId,
    required this.organizerName,
    required this.organizerType,
    required this.categoryId,
    required this.categoryName,
    required this.title,
    required this.venue,
    required this.descriptionMd,
    required this.startsAt,
    this.endsAt,
    required this.status,
    this.statusNote,
    this.videoUrl,
    this.registrationUrl,
    this.publishedAt,
    this.createdAt,
    this.updatedAt,
    this.thumbPath,
    this.isInterested = false,
    this.photos = const [],
    this.registrationOpensAt,
    this.registrationClosesAt,
    this.cardDateMode = CardDateMode.event,
    this.cardDateText,
    this.descriptionDoc,
    this.descriptionText = '',
    this.videoPlatform,
    this.videoKind,
    this.videoTitle,
    this.videoDurationS,
    this.videoCoverPath,
    this.videoCoverSource = VideoCoverSource.auto,
    this.videoPlayable = false,
    this.photoCount,
    this.unpublishReason,
  });

  final String id;
  final String organizerId;
  final String organizerName;
  final OrganizerType organizerType;
  final String categoryId;
  final String categoryName;
  final String title;
  final String venue;
  final String descriptionMd;
  final DateTime startsAt;
  final DateTime? endsAt;
  final EventStatus status;
  final String? statusNote;
  final String? videoUrl;
  final String? registrationUrl;
  final DateTime? publishedAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? thumbPath;
  final bool isInterested;
  final List<EventPhoto> photos;

  /// CR-01.2 registration period (optional).
  final DateTime? registrationOpensAt;
  final DateTime? registrationClosesAt;

  /// CR-01.5 date shown on the card.
  final CardDateMode cardDateMode;
  final String? cardDateText;

  /// CR-09.5.10 rich-text description (Quill Delta ops); null for events
  /// written before 1.1, which keep [descriptionMd].
  final List<dynamic>? descriptionDoc;

  /// Plain-text copy of the description (search, previews, counts).
  final String descriptionText;

  /// CR-10 video details from the link check.
  final String? videoPlatform;
  final String? videoKind;
  final String? videoTitle;
  final int? videoDurationS;
  final String? videoCoverPath;
  final VideoCoverSource videoCoverSource;
  final bool videoPlayable;

  /// Number of photos (lists carry only the first thumbnail).
  final int? photoCount;

  /// CR-05.2 – why a Super Admin moved the event back to drafts (shown
  /// to its Admins until it is published again).
  final String? unpublishReason;

  int get photoTotal => photoCount ?? photos.length;
  bool get hasVideo => (videoUrl ?? '').isNotEmpty;

  DateTime get endsEffective => endsAt ?? startsAt;

  /// CR-01.2.4 / CR-01.2.5.
  RegistrationState registrationState([DateTime? at]) {
    if (isCancelled || (registrationOpensAt == null && registrationClosesAt == null)) {
      return RegistrationState.none;
    }
    final now = (at ?? DateTime.now()).toUtc();
    if (registrationOpensAt != null && now.isBefore(registrationOpensAt!)) return RegistrationState.opensSoon;
    if (registrationClosesAt != null && !now.isBefore(registrationClosesAt!)) return RegistrationState.closed;
    return RegistrationState.open;
  }

  /// CR-01.6: a Register button only with a link, never for cancelled
  /// events or after registration closed.
  bool get showsRegister =>
      (registrationUrl ?? '').isNotEmpty && !isCancelled && registrationState() != RegistrationState.closed;

  bool get hasStarted => !DateTime.now().toUtc().isBefore(startsAt.toUtc());
  bool get hasEnded => DateTime.now().toUtc().isAfter(endsEffective.toUtc());
  bool get isOngoing => hasStarted && !hasEnded;
  bool get isDraft => status == EventStatus.draft;
  bool get isCancelled => status == EventStatus.cancelled;
  bool get isPostponed => status == EventStatus.postponed;

  /// CR-13.12 – Interested is available on published and postponed events
  /// until they end (not on cancelled events).
  bool get canChangeInterest =>
      (status == EventStatus.published || status == EventStatus.postponed) && !hasEnded;

  /// First photo's thumbnail (lists) or null.
  /// The card picture: the cover photo; without photos the video picture
  /// (CR-10.4.2) – the stored cover, or for links saved before 1.1 the
  /// YouTube picture (CR-10.6.5).
  String? get cardImage =>
      thumbPath ?? (photos.isEmpty ? null : photos.first.thumbPath) ?? videoCoverPath ?? legacyVideoPicture;

  /// CR-10.6.5 – YouTube links saved before 1.1 still get their picture.
  String? get legacyVideoPicture {
    final url = videoUrl;
    if (url == null || videoCoverPath != null) return null;
    final m = RegExp(r'(?:youtu\.be/|youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|live/|embed/))([A-Za-z0-9_-]{6,20})')
        .firstMatch(url);
    return m == null ? null : 'https://img.youtube.com/vi/${m[1]}/hqdefault.jpg';
  }

  /// The picture of the video card (CR-10.4.1): stored cover first.
  String? get videoPicture => videoCoverPath ?? legacyVideoPicture;

  static DateTime? _dt(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();

  factory EventItem.fromJson(Map<String, dynamic> j) => EventItem(
        id: j['id'] as String,
        organizerId: j['organizer_id'] as String,
        organizerName: (j['organizer_name'] ?? '') as String,
        organizerType: OrganizerType.parse(j['organizer_type'] as String?),
        categoryId: j['category_id'] as String,
        categoryName: (j['category_name'] ?? '') as String,
        title: (j['title'] ?? '') as String,
        venue: (j['venue'] ?? '') as String,
        descriptionMd: (j['description_md'] ?? '') as String,
        startsAt: _dt(j['starts_at'])!,
        endsAt: _dt(j['ends_at']),
        status: EventStatus.parse(j['status'] as String?),
        statusNote: j['status_note'] as String?,
        videoUrl: j['video_url'] as String?,
        registrationUrl: j['registration_url'] as String?,
        publishedAt: _dt(j['published_at']),
        createdAt: _dt(j['created_at']),
        updatedAt: _dt(j['updated_at']),
        thumbPath: j['thumb_path'] as String?,
        isInterested: (j['is_interested'] ?? false) as bool,
        photos: [
          for (final p in (j['photos'] as List? ?? const []))
            EventPhoto.fromJson(Map<String, dynamic>.from(p as Map)),
        ],
        registrationOpensAt: _dt(j['registration_opens_at']),
        registrationClosesAt: _dt(j['registration_closes_at']),
        cardDateMode: CardDateMode.parse(j['card_date_mode'] as String?),
        cardDateText: j['card_date_text'] as String?,
        descriptionDoc: j['description_doc'] is List ? List<dynamic>.from(j['description_doc'] as List) : null,
        descriptionText: (j['description_text'] ?? j['description_md'] ?? '') as String,
        videoPlatform: j['video_platform'] as String?,
        videoKind: j['video_kind'] as String?,
        videoTitle: j['video_title'] as String?,
        videoDurationS: (j['video_duration_s'] as num?)?.toInt(),
        videoCoverPath: j['video_cover_path'] as String?,
        videoCoverSource: VideoCoverSource.parse(j['video_cover_source'] as String?),
        videoPlayable: (j['video_playable'] ?? false) as bool,
        photoCount: (j['photo_count'] as num?)?.toInt(),
        unpublishReason: j['unpublish_reason'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'organizer_id': organizerId,
        'organizer_name': organizerName,
        'organizer_type': organizerType.db,
        'category_id': categoryId,
        'category_name': categoryName,
        'title': title,
        'venue': venue,
        'description_md': descriptionMd,
        'starts_at': startsAt.toUtc().toIso8601String(),
        'ends_at': endsAt?.toUtc().toIso8601String(),
        'status': status.db,
        'status_note': statusNote,
        'video_url': videoUrl,
        'registration_url': registrationUrl,
        'published_at': publishedAt?.toIso8601String(),
        'created_at': createdAt?.toIso8601String(),
        'updated_at': updatedAt?.toIso8601String(),
        'thumb_path': thumbPath,
        'is_interested': isInterested,
        'photos': photos.map((p) => p.toJson()).toList(),
        'registration_opens_at': registrationOpensAt?.toUtc().toIso8601String(),
        'registration_closes_at': registrationClosesAt?.toUtc().toIso8601String(),
        'card_date_mode': cardDateMode.db,
        'card_date_text': cardDateText,
        'description_doc': descriptionDoc,
        'description_text': descriptionText,
        'video_platform': videoPlatform,
        'video_kind': videoKind,
        'video_title': videoTitle,
        'video_duration_s': videoDurationS,
        'video_cover_path': videoCoverPath,
        'video_cover_source': videoCoverSource.db,
        'video_playable': videoPlayable,
        'photo_count': photoCount,
        'unpublish_reason': unpublishReason,
      };

  EventItem copyWith({
    bool? isInterested,
    EventStatus? status,
    String? statusNote,
    String? categoryId,
    String? categoryName,
    String? organizerName,
    OrganizerType? organizerType,
    List<EventPhoto>? photos,
    String? unpublishReason,
    bool clearUnpublish = false,
  }) =>
      EventItem.fromJson({
        ...toJson(),
        'unpublish_reason': clearUnpublish ? null : (unpublishReason ?? this.unpublishReason),
        'organizer_name': organizerName ?? this.organizerName,
        'organizer_type': (organizerType ?? this.organizerType).db,
        'is_interested': isInterested ?? this.isInterested,
        'status': (status ?? this.status).db,
        'status_note': statusNote ?? this.statusNote,
        'category_id': categoryId ?? this.categoryId,
        'category_name': categoryName ?? this.categoryName,
        'photos': (photos ?? this.photos).map((p) => p.toJson()).toList(),
      });
}

/// A photo in the event form: already uploaded ([existing]) or newly
/// picked from the phone ([localPath], with its original size).
class PhotoSlot {
  const PhotoSlot.existing(EventPhoto this.existing)
      : localPath = null,
        bytes = null,
        copyOf = null;
  const PhotoSlot.local(String this.localPath, {this.bytes})
      : existing = null,
        copyOf = null;

  /// CR-04.2.3 – a photo of the event being duplicated; it is copied as a
  /// new file when the copy is saved. [localPath] is only its key.
  PhotoSlot.copy(EventPhoto source)
      : existing = null,
        copyOf = source,
        localPath = 'copy:${source.id}',
        bytes = null;

  final EventPhoto? existing;
  final String? localPath;
  final int? bytes;
  final EventPhoto? copyOf;

  bool get isNew => existing == null;

  /// What the form shows for this slot.
  String? get displayPath => existing?.thumbPath ?? copyOf?.thumbPath ?? localPath;
}

/// CR-10 – what the link check found about a video link.
class VideoInfo {
  const VideoInfo({
    required this.url,
    this.platform,
    this.kind,
    this.title,
    this.durationS,
    this.thumbnailUrl,
    this.playable = false,
    this.postLink = false,
    this.maybePrivate = false,
    this.checked = true,
  });

  /// Final address after short links were followed (CR-10.2.2).
  final String url;
  final String? platform;
  final String? kind;
  final String? title;
  final int? durationS;
  final String? thumbnailUrl;
  final bool playable;
  final bool postLink;
  final bool maybePrivate;

  /// False when the check failed (CR-10.2.5).
  final bool checked;

  factory VideoInfo.fromJson(String url, Map<String, dynamic> j) => VideoInfo(
        url: (j['final_url'] as String?) ?? url,
        platform: j['platform'] as String?,
        kind: j['kind'] as String?,
        title: j['title'] as String?,
        durationS: (j['duration_s'] as num?)?.toInt(),
        thumbnailUrl: j['thumbnail_url'] as String?,
        playable: (j['playable'] ?? false) as bool,
        postLink: (j['post_link'] ?? false) as bool,
        maybePrivate: (j['maybe_private'] ?? false) as bool,
        checked: (j['checked'] ?? true) as bool,
      );
}

/// CR-10.3.3 – the cover the admin chose for the video card.
class VideoCoverChoice {
  const VideoCoverChoice.auto({this.thumbnailUrl})
      : source = VideoCoverSource.auto,
        photoIndex = null,
        localPath = null,
        copyPath = null;
  const VideoCoverChoice.photo(int this.photoIndex)
      : source = VideoCoverSource.photo,
        thumbnailUrl = null,
        localPath = null,
        copyPath = null;
  const VideoCoverChoice.picked(String this.localPath)
      : source = VideoCoverSource.picked,
        thumbnailUrl = null,
        photoIndex = null,
        copyPath = null;
  const VideoCoverChoice.copy(String this.copyPath, this.source)
      : thumbnailUrl = null,
        photoIndex = null,
        localPath = null;

  final VideoCoverSource source;

  /// auto: the picture address found by the link check (downloaded and
  /// stored when the event is saved). Null keeps the current file.
  final String? thumbnailUrl;

  /// photo: index into the form's photo list (new photos have no path yet).
  final int? photoIndex;

  /// picked: a picture chosen from the phone.
  final String? localPath;

  /// CR-04.2.3 – duplicating: the original's own cover file, copied as a
  /// new file when the copy is saved (auto and picked covers).
  final String? copyPath;
}

/// Everything the event form saves (R4 table).
class EventDraft {
  const EventDraft({
    required this.organizerId,
    required this.categoryId,
    required this.title,
    required this.venue,
    this.descriptionMd = '',
    this.descriptionDoc,
    required this.startsAt,
    this.endsAt,
    this.videoUrl,
    this.registrationUrl,
    this.photos = const [],
    this.registrationOpensAt,
    this.registrationClosesAt,
    this.cardDateMode = CardDateMode.event,
    this.cardDateText,
    this.video,
    this.cover,
  });

  final String organizerId;
  final String categoryId;
  final String title;
  final String venue;

  /// Old-style text; only used when [descriptionDoc] is null.
  final String descriptionMd;

  /// CR-09.5.10 rich-text document (Quill Delta ops).
  final List<dynamic>? descriptionDoc;
  final DateTime startsAt;
  final DateTime? endsAt;
  final String? videoUrl;
  final String? registrationUrl;
  final List<PhotoSlot> photos;
  final DateTime? registrationOpensAt;
  final DateTime? registrationClosesAt;
  final CardDateMode cardDateMode;
  final String? cardDateText;

  /// Details of [videoUrl] from the link check (null: unchanged).
  final VideoInfo? video;

  /// The video cover chosen in the form (null: unchanged).
  final VideoCoverChoice? cover;

  Map<String, dynamic> toRow({bool includeOrganizer = true}) {
    final link = (videoUrl ?? '').trim();
    return {
      if (includeOrganizer) 'organizer_id': organizerId,
      'category_id': categoryId,
      'title': title.trim(),
      'venue': venue.trim(),
      if (descriptionDoc != null) 'description_doc': descriptionDoc else 'description_md': descriptionMd.trim(),
      'starts_at': startsAt.toUtc().toIso8601String(),
      'ends_at': endsAt?.toUtc().toIso8601String(),
      'video_url': link.isEmpty ? null : link,
      if (video != null || link.isEmpty) ...{
        'video_platform': link.isEmpty ? null : video?.platform,
        'video_kind': link.isEmpty ? null : video?.kind,
        'video_title': link.isEmpty ? null : video?.title,
        'video_duration_s': link.isEmpty ? null : video?.durationS,
        'video_playable': link.isNotEmpty && (video?.playable ?? false),
      },
      if (link.isEmpty) 'video_cover_source': 'auto' else if (cover != null) 'video_cover_source': cover!.source.db,
      'registration_url': (registrationUrl ?? '').trim().isEmpty ? null : registrationUrl!.trim(),
      'registration_opens_at': registrationOpensAt?.toUtc().toIso8601String(),
      'registration_closes_at': registrationClosesAt?.toUtc().toIso8601String(),
      'card_date_mode': cardDateMode.db,
      'card_date_text': cardDateMode == CardDateMode.custom ? cardDateText?.trim() : null,
    };
  }
}

enum FeedSort {
  soonest('Soonest first'),
  newest('Newly posted');

  // 1.1: "Most popular" removed together with the Interested counter.
  const FeedSort(this.label);
  final String label;
}

/// Filters of the Feed and the Super Admin Events tab (B5, B7).
class FeedQuery {
  const FeedQuery({
    this.search = '',
    this.organizerId,
    this.categoryId,
    this.sort = FeedSort.soonest,
    this.includeDrafts = false,
    this.registrationOpen = false,
  });

  /// CR-01.2.6 "Registration open" chip.
  final bool registrationOpen;

  final String search;
  final String? organizerId;
  final String? categoryId;
  final FeedSort sort;
  final bool includeDrafts;

  FeedQuery copyWith({
    String? search,
    String? organizerId,
    bool clearOrganizer = false,
    String? categoryId,
    bool clearCategory = false,
    FeedSort? sort,
    bool? includeDrafts,
    bool? registrationOpen,
  }) =>
      FeedQuery(
        search: search ?? this.search,
        organizerId: clearOrganizer ? null : (organizerId ?? this.organizerId),
        categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
        sort: sort ?? this.sort,
        includeDrafts: includeDrafts ?? this.includeDrafts,
        registrationOpen: registrationOpen ?? this.registrationOpen,
      );

  bool get isFiltered => search.trim().isNotEmpty || organizerId != null || categoryId != null || registrationOpen;

  /// CR-02.5.2 – "Clear filters": search, organizer, category and the
  /// "Registration open" chip removed; the sort order stays.
  FeedQuery cleared() => FeedQuery(sort: sort, includeDrafts: includeDrafts);

  @override
  bool operator ==(Object other) =>
      other is FeedQuery &&
      other.search == search &&
      other.organizerId == organizerId &&
      other.categoryId == categoryId &&
      other.sort == sort &&
      other.includeDrafts == includeDrafts &&
      other.registrationOpen == registrationOpen;

  @override
  int get hashCode => Object.hash(search, organizerId, categoryId, sort, includeDrafts, registrationOpen);
}

/// CR-02.6.4 – number of upcoming events per organizer and per category
/// (the pulse icon in the filter lists). Missing ids have none.
class UpcomingCounts {
  const UpcomingCounts({this.organizers = const {}, this.categories = const {}});

  static const none = UpcomingCounts();

  final Map<String, int> organizers;
  final Map<String, int> categories;

  int organizer(String id) => organizers[id] ?? 0;
  int category(String id) => categories[id] ?? 0;
}

// ── Stage 6 models ───────────────────────────────────────────────────────

enum ReportReason {
  falseInformation('false_information', 'False or misleading information'),
  inappropriate('inappropriate', 'Inappropriate content'),
  spam('spam', 'Spam'),
  harmfulLink('harmful_link', 'Harmful or suspicious link'),
  other('other', 'Something else');

  const ReportReason(this.db, this.label);
  final String db;
  final String label;

  static ReportReason parse(String? v) =>
      ReportReason.values.firstWhere((r) => r.db == v, orElse: () => ReportReason.other);
}

/// CR-20.6 – Open → Fixed by organizer (optional) → Closed / Dismissed /
/// Unpublished.
enum ReportStatus {
  open('open', 'Open'),
  organizerFixed('organizer_fixed', 'Fixed by organizer — awaiting review'),
  closed('closed', 'Closed'),
  dismissed('dismissed', 'Dismissed'),
  unpublished('unpublished', 'Unpublished');

  const ReportStatus(this.db, this.label);
  final String db;
  final String label;

  bool get isPending => this == open || this == organizerFixed;

  static ReportStatus parse(String? v) =>
      values.firstWhere((s) => s.db == v, orElse: () => v == 'actioned' ? closed : open);
}

class ReportItem {
  const ReportItem({
    required this.reportId,
    required this.eventId,
    required this.eventTitle,
    required this.organizerName,
    required this.reason,
    this.details,
    this.reporterName,
    required this.createdAt,
    this.openCount = 1,
    this.status = ReportStatus.open,
    this.adminResponse,
    this.adminRespondedAt,
  });

  final String reportId;
  final String eventId;
  final String eventTitle;
  final String organizerName;
  final ReportReason reason;
  final String? details;
  final String? reporterName;
  final DateTime createdAt;
  final int openCount;

  /// CR-20 – state and the Admin's note for the Super Admins.
  final ReportStatus status;
  final String? adminResponse;
  final DateTime? adminRespondedAt;

  factory ReportItem.fromJson(Map<String, dynamic> j) => ReportItem(
        reportId: j['report_id'] as String,
        eventId: j['event_id'] as String,
        eventTitle: (j['event_title'] ?? '') as String,
        organizerName: (j['organizer_name'] ?? '') as String,
        reason: ReportReason.parse(j['reason'] as String?),
        details: j['details'] as String?,
        reporterName: j['reporter_name'] as String?,
        createdAt: DateTime.parse(j['created_at'] as String).toUtc(),
        openCount: ((j['open_count'] ?? 1) as num).toInt(),
        status: ReportStatus.parse(j['status'] as String?),
        adminResponse: j['admin_response'] as String?,
        adminRespondedAt: j['admin_responded_at'] == null ? null : DateTime.parse(j['admin_responded_at'] as String).toUtc(),
      );
}

/// Insights (B5): events per category in the next 14 days.
/// CR-07.2 / CR-07.4 – the Insights screen: every upcoming event
/// (published or postponed, not ended).
class InsightsSummary {
  const InsightsSummary({
    this.total = 0,
    this.registrationOpen = 0,
    this.following,
    this.categories = const [],
  });

  final int total;
  final int registrationOpen;

  /// Null when the person follows nothing (the card is hidden).
  final int? following;
  final List<InsightRow> categories;

  factory InsightsSummary.fromJson(Map<String, dynamic> j) => InsightsSummary(
        total: ((j['total'] ?? 0) as num).toInt(),
        registrationOpen: ((j['registration_open'] ?? 0) as num).toInt(),
        following: (j['following'] as num?)?.toInt(),
        categories: [
          for (final c in (j['categories'] as List? ?? const []))
            InsightRow.fromJson(Map<String, dynamic>.from(c as Map)),
        ],
      );

  Map<String, dynamic> toJson() => {
        'total': total,
        'registration_open': registrationOpen,
        'following': following,
        'categories': [
          for (final c in categories)
            {'category_id': c.categoryId, 'category_name': c.categoryName, 'event_count': c.count},
        ],
      };
}

/// Which list an Insights number opens (CR-07.3.2).
enum InsightList { all, registrationOpen, following, category }

class InsightRow {
  const InsightRow({required this.categoryId, required this.categoryName, required this.count});

  final String categoryId;
  final String categoryName;
  final int count;

  factory InsightRow.fromJson(Map<String, dynamic> j) => InsightRow(
        categoryId: j['category_id'] as String,
        categoryName: (j['category_name'] ?? '') as String,
        count: ((j['event_count'] ?? 0) as num).toInt(),
      );
}
