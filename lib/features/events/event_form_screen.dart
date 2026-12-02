import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/app_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/rich/rich_doc.dart';
import '../../core/services/link_opener.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/links.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/profile_avatar.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../core/widgets/search_picker.dart';
import '../../data/models/event.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/events_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../../state/session_hooks.dart';
import '../common/pickers.dart';
import 'event_details_screen.dart';
import 'event_form_checks.dart';
import 'event_preview_screen.dart';
import 'video/video_card.dart';
import 'video/video_playback.dart';
import 'widgets/date_time_field.dart';
import 'widgets/description_editor.dart';
import 'widgets/event_widgets.dart';
import 'widgets/photo_picker_field.dart';

/// Create / edit an event (R4 table, B6 "Create Event", B7 "Post Event").
///
/// 1.1 (CR-09.1, CR-09.2, CR-09.6):
/// * Edit first loads the complete event; on failure it shows Retry and
///   never an empty form.
/// * Leaving with unsaved changes asks first; an unsaved copy of the typed
///   text is kept on the phone and offered again after a crash.
/// * The form closes only after a successful save. After the first save of a
///   new event it is the Edit form of that draft, so Publish never creates a
///   second copy; failed photos are marked with Retry.
/// * Problems are marked on their fields, listed in a red box at the top,
///   and the form scrolls to the first one.
///
/// Phase 2: 60-day window and quick dates (CR-01.1, CR-01.4), registration
/// period and card date (CR-01.2, CR-01.5), links in any form (CR-09.3),
/// rich-text description (CR-09.5), 5 photos (CR-08) and the video link
/// check with its card and cover (CR-10).
class EventFormScreen extends ConsumerStatefulWidget {
  const EventFormScreen({super.key, this.existing, this.duplicateOf});

  /// The event to edit (often a card without its description: the full
  /// event is loaded first).
  final EventItem? existing;

  /// CR-04.2 – the event to copy into a new draft (loaded first too).
  final EventItem? duplicateOf;

  @override
  ConsumerState<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends ConsumerState<EventFormScreen> {
  final _scroll = ScrollController();
  final _title = TextEditingController();
  final _venue = TextEditingController();
  final _video = TextEditingController();
  final _registration = TextEditingController();
  final _cardText = TextEditingController();
  final _focus = {
    EventField.title: FocusNode(),
    EventField.venue: FocusNode(),
    EventField.cardDate: FocusNode(),
    EventField.registration: FocusNode(),
    EventField.description: FocusNode(),
    EventField.video: FocusNode(),
  };
  final _keys = {for (final f in EventField.values) f: GlobalKey()};
  final _topKey = GlobalKey();

  String? _organizerId;
  String? _categoryId;
  DateTime? _start;
  DateTime? _end;
  DateTime? _regOpens;
  DateTime? _regCloses;
  CardDateMode _cardMode = CardDateMode.event;
  List<DeltaOp> _doc = RichDoc.fromPlain('');
  List<PhotoSlot> _photos = [];
  Set<String> _failedPhotos = {};

  // ── Video link (CR-10.2) ──
  VideoInfo? _videoInfo;
  String? _videoCheckedFor;
  bool _checkingVideo = false;

  /// null: the cover is unchanged (CR-10.3.3).
  VideoCoverChoice? _cover;

  /// The saved event (complete, with all photos); null for a new event
  /// until its first save (CR-09.2.3).
  EventItem? _event;
  bool _loading = false;
  AppException? _loadError;

  /// null: nothing tried yet; otherwise the last action (true = Publish).
  bool? _attempt;
  final Map<EventField, (String, Object?)> _server = {};
  bool _offline = false;
  String? _busyStep;
  String _baseline = '';
  Timer? _copyTimer;
  bool _leaving = false;
  bool _filling = false;

  /// Id of a draft created by this form whose details could not be
  /// re-read yet: the next save updates it instead of creating another.
  String? _draftId;

  bool get _editing => _event != null || _draftId != null;
  bool get _isLive => _event != null && _event!.status != EventStatus.draft;
  bool get _ready => !_loading && _loadError == null;
  bool get _busy => _busyStep != null;
  String get _copyName => 'eventForm.${_event?.id ?? _draftId ?? widget.existing?.id ?? (widget.duplicateOf == null ? 'new' : 'copy.${widget.duplicateOf!.id}')}';
  AppLimits get _limits => ref.read(appLimitsProvider).value ?? AppLimits.defaults;

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _venue, _video, _registration, _cardText]) {
      c.addListener(_changed);
    }
    _focus[EventField.video]!.addListener(() {
      if (!_focus[EventField.video]!.hasFocus) _checkVideo();
    });
    if (widget.existing == null && widget.duplicateOf == null) {
      final profile = ref.read(currentProfileProvider);
      if (profile?.role == UserRole.admin) _organizerId = profile?.organizerId;
      _baseline = _snapshot();
      WidgetsBinding.instance.addPostFrameCallback((_) => _offerRestore());
    } else {
      _loading = true;
      _load();
    }
  }

  @override
  void dispose() {
    _copyTimer?.cancel();
    for (final c in [_title, _venue, _video, _registration, _cardText]) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  // ── CR-09.1.1 / 09.1.2: load the complete event first ────────────────

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final full = await ref.read(eventRepositoryProvider).getEvent((widget.existing ?? widget.duplicateOf)!.id);
      if (!mounted) return;
      if (full == null) {
        setState(() {
          _loading = false;
          _loadError = const AppException('This event is no longer available.');
        });
        return;
      }
      widget.duplicateOf != null ? _fillCopy(full) : _fill(full);
      setState(() => _loading = false);
      WidgetsBinding.instance.addPostFrameCallback((_) => _offerRestore());
    } on AppException catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e;
        });
      }
    }
  }

  void _fill(EventItem e) {
    _filling = true;
    _event = e;
    _organizerId = e.organizerId;
    _categoryId = e.categoryId;
    _title.text = e.title;
    _venue.text = e.venue;
    // CR-09.5.10 – an old Markdown description is converted on opening.
    _doc = RichDoc.forEvent(doc: e.descriptionDoc, markdown: e.descriptionMd);
    _video.text = e.videoUrl ?? '';
    _videoCheckedFor = e.videoUrl;
    _videoInfo = null;
    _cover = null;
    _registration.text = e.registrationUrl ?? '';
    _start = e.startsAt;
    _end = e.endsAt;
    _regOpens = e.registrationOpensAt;
    _regCloses = e.registrationClosesAt;
    _cardMode = e.cardDateMode;
    _cardText.text = e.cardDateText ?? '';
    _photos = [for (final p in e.photos) PhotoSlot.existing(p)];
    _failedPhotos = {};
    _baseline = _snapshot();
    _filling = false;
  }

  /// CR-04.2.2 – same organizer, category, title + " (copy)", venue,
  /// description, links, video link and cover, card date option and photos;
  /// start, end and registration dates empty. Interested marks, reports,
  /// feedback and messages are never copied (CR-04.2.3); photos and the
  /// cover become new files when the copy is saved.
  void _fillCopy(EventItem e) {
    _filling = true;
    _event = null;
    _organizerId = e.organizerId;
    _categoryId = e.categoryId;
    const suffix = ' (copy)';
    _title.text = e.title.length + suffix.length <= AppRules.titleMax
        ? '${e.title}$suffix'
        : '${e.title.substring(0, AppRules.titleMax - suffix.length).trimRight()}$suffix';
    _venue.text = e.venue;
    _doc = RichDoc.forEvent(doc: e.descriptionDoc, markdown: e.descriptionMd);
    _video.text = e.videoUrl ?? '';
    _videoCheckedFor = e.videoUrl;
    _videoInfo = e.videoUrl == null
        ? null
        : VideoInfo(
            url: e.videoUrl!,
            platform: e.videoPlatform,
            kind: e.videoKind,
            title: e.videoTitle,
            durationS: e.videoDurationS,
            playable: e.videoPlayable,
          );
    _photos = [for (final p in e.photos) PhotoSlot.copy(p)];
    final coverPath = e.videoCoverPath;
    _cover = switch (e.videoCoverSource) {
      _ when e.videoUrl == null || coverPath == null => null,
      VideoCoverSource.photo => VideoCoverChoice.photo(
          e.photos.indexWhere((p) => p.fullPath == coverPath).clamp(0, e.photos.isEmpty ? 0 : e.photos.length - 1)),
      final source => VideoCoverChoice.copy(coverPath, source),
    };
    _registration.text = e.registrationUrl ?? '';
    _start = null;
    _end = null;
    _regOpens = null;
    _regCloses = null;
    _cardMode = e.cardDateMode;
    _cardText.text = e.cardDateText ?? '';
    _failedPhotos = {};
    _baseline = _snapshot();
    _filling = false;
  }

  /// CR-04.3 – the card and Event details exactly as Users will see them,
  /// from the current form values; nothing is saved.
  void _preview() {
    final refData = ref.read(referenceDataProvider).value;
    final org = refData?.organizers.where((o) => o.id == _organizerId).firstOrNull;
    final cat = refData?.categories.where((c) => c.id == _categoryId).firstOrNull;
    final start = _start ?? DateTime.now().toUtc().add(const Duration(days: 7));
    final doc = RichDoc.normalize(_doc);
    final photos = [
      for (var i = 0; i < _photos.length; i++)
        EventPhoto(
          id: 'preview-$i',
          eventId: 'preview',
          fullPath: _photos[i].existing?.fullPath ?? _photos[i].copyOf?.fullPath ?? _photos[i].localPath!,
          thumbPath: _photos[i].displayPath!,
          width: _photos[i].existing?.width ?? _photos[i].copyOf?.width,
          height: _photos[i].existing?.height ?? _photos[i].copyOf?.height,
          sortOrder: i,
        ),
    ];
    final c = _cover;
    final videoLink = LinkRules.clean(_video.text);
    final coverPath = videoLink == null
        ? null
        : switch (c) {
            null => _event?.videoCoverPath,
            VideoCoverChoice(copyPath: final String path) => path,
            VideoCoverChoice(source: VideoCoverSource.auto) => c.thumbnailUrl ?? _videoInfo?.thumbnailUrl,
            VideoCoverChoice(source: VideoCoverSource.photo) =>
              (c.photoIndex ?? 0) < photos.length ? photos[c.photoIndex ?? 0].fullPath : null,
            VideoCoverChoice(source: VideoCoverSource.picked) => c.localPath,
          };
    final item = EventItem.fromJson({
      'id': 'preview-${_event?.id ?? 'new'}',
      'organizer_id': _organizerId ?? '',
      'organizer_name': org?.name ?? 'Organizer',
      'organizer_type': (org?.type ?? OrganizerType.club).db,
      'category_id': _categoryId ?? '',
      'category_name': cat?.name ?? 'Category',
      'title': _title.text.trim().isEmpty ? 'Untitled event' : _title.text.trim(),
      'venue': _venue.text.trim(),
      'description_md': '',
      'description_doc': doc,
      'description_text': RichDoc.plainText(doc),
      'starts_at': start.toIso8601String(),
      'ends_at': _end?.toIso8601String(),
      'status': EventStatus.published.db,
      'registration_url': LinkRules.clean(_registration.text),
      'registration_opens_at': _regOpens?.toIso8601String(),
      'registration_closes_at': _regCloses?.toIso8601String(),
      'card_date_mode': _cardMode.db,
      'card_date_text': _cardMode == CardDateMode.custom ? _cardText.text.trim() : null,
      'video_url': videoLink,
      'video_platform': videoLink == null ? null : (_videoInfo?.platform ?? _event?.videoPlatform),
      'video_kind': videoLink == null ? null : (_videoInfo?.kind ?? _event?.videoKind),
      'video_title': videoLink == null ? null : (_videoInfo?.title ?? _event?.videoTitle),
      'video_duration_s': videoLink == null ? null : (_videoInfo?.durationS ?? _event?.videoDurationS),
      'video_playable': videoLink != null && (_videoInfo?.playable ?? _event?.videoPlayable ?? false),
      'video_cover_path': coverPath,
      'video_cover_source': (c?.source ?? VideoCoverSource.auto).db,
      'thumb_path': photos.isEmpty ? null : photos.first.thumbPath,
      'photo_count': photos.length,
      'photos': [for (final p in photos) p.toJson()],
      'is_interested': false,
    });
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => EventPreviewScreen(event: item, datesMissing: _start == null),
    ));
  }

  // ── Unsaved changes (CR-09.1.3 / 09.1.4) ─────────────────────────────

  Map<String, Object?> _values() => {
        'organizer': _organizerId,
        'category': _categoryId,
        'title': _title.text,
        'venue': _venue.text,
        'doc': jsonEncode(RichDoc.normalize(_doc)),
        'video': _video.text,
        'registration': _registration.text,
        'start': _start?.toIso8601String(),
        'end': _end?.toIso8601String(),
        'regOpens': _regOpens?.toIso8601String(),
        'regCloses': _regCloses?.toIso8601String(),
        'cardMode': _cardMode.db,
        'cardText': _cardText.text,
      };

  String _snapshot() => [
        ..._values().values.map((v) => '$v'),
        for (final p in _photos) p.existing?.id ?? p.localPath,
        '${_cover?.source}:${_cover?.photoIndex}:${_cover?.localPath}',
      ].join('\u0001');

  bool get _dirty => _ready && _snapshot() != _baseline;

  void _changed() {
    if (!mounted || _filling) return;
    setState(() {});
    _copyTimer?.cancel();
    _copyTimer = Timer(const Duration(milliseconds: 700), _saveCopy);
  }

  Future<void> _saveCopy() async {
    if (!mounted || !_ready || _leaving) return;
    final cache = ref.read(localCacheProvider);
    if (_dirty) {
      await cache.writeJson(_copyName, _values());
    } else {
      await cache.remove(_copyName);
    }
  }

  Future<void> _dropCopy() async {
    _copyTimer?.cancel();
    final cache = ref.read(localCacheProvider);
    await cache.remove(_copyName);
    await cache.remove('eventForm.new');
  }

  Future<void> _offerRestore() async {
    if (!mounted) return;
    final saved = ref.read(localCacheProvider).readJson(_copyName);
    if (saved is! Map) return;
    final copy = Map<String, Object?>.from(saved);
    final now = _values();
    final same = copy.entries.every((e) => '${now[e.key]}' == '${e.value}');
    if (same) {
      await ref.read(localCacheProvider).remove(_copyName);
      return;
    }
    final restore = await confirmDialog(
      context,
      title: 'Restore your unsaved changes?',
      message: 'DIU Pulse kept what you typed in this form the last time.',
      confirmLabel: 'Restore',
      cancelLabel: 'Discard',
    );
    if (!mounted) return;
    if (!restore) {
      await ref.read(localCacheProvider).remove(_copyName);
      return;
    }
    DateTime? date(Object? v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;
    List<DeltaOp>? doc;
    try {
      if (copy['doc'] is String) doc = RichDoc.normalize(jsonDecode(copy['doc'] as String) as List);
    } catch (_) {
      doc = null;
    }
    setState(() {
      if (!_editing) _organizerId = (copy['organizer'] as String?) ?? _organizerId;
      _categoryId = (copy['category'] as String?) ?? _categoryId;
      _title.text = '${copy['title'] ?? ''}';
      _venue.text = '${copy['venue'] ?? ''}';
      _doc = doc ?? RichDoc.fromMarkdown('${copy['description'] ?? ''}');
      _video.text = '${copy['video'] ?? ''}';
      _registration.text = '${copy['registration'] ?? ''}';
      _start = date(copy['start']) ?? _start;
      _end = date(copy['end']);
      _regOpens = date(copy['regOpens']);
      _regCloses = date(copy['regCloses']);
      _cardMode = CardDateMode.parse(copy['cardMode'] as String?);
      _cardText.text = '${copy['cardText'] ?? ''}';
    });
    if (_video.text.trim().isNotEmpty) unawaited(_checkVideo());
  }

  Future<void> _confirmLeave() async {
    if (_busy) return;
    final discard = await confirmDialog(
      context,
      title: 'Discard your changes?',
      message: 'What you changed since the last save will be lost.',
      confirmLabel: 'Discard',
      cancelLabel: 'Keep editing',
      destructive: true,
    );
    if (!discard || !mounted) return;
    _leaving = true;
    await _dropCopy();
    if (mounted) Navigator.of(context).pop();
  }

  // ── Video link check (CR-10.2) ───────────────────────────────────────

  Future<void> _checkVideo() async {
    final text = _video.text.trim();
    if (text.isEmpty) {
      if (_videoInfo != null || _videoCheckedFor != null) {
        setState(() {
          _videoInfo = null;
          _videoCheckedFor = null;
          _cover = null;
        });
      }
      return;
    }
    final check = LinkRules.check(text);
    if (!check.ok || check.url == _videoCheckedFor || check.url == _videoInfo?.url || _checkingVideo) return;
    setState(() => _checkingVideo = true);
    final info = await ref.read(eventRepositoryProvider).checkVideoLink(check.url!);
    if (!mounted) return;
    setState(() {
      _checkingVideo = false;
      _videoInfo = info;
      _videoCheckedFor = info.url;
      // CR-10.2.2 – the final address is saved.
      if (_video.text.trim() != info.url) {
        _filling = true;
        _video.text = info.url;
        _filling = false;
      }
      // A chosen photo or picture stays; otherwise the new automatic picture.
      if (_cover == null || _cover!.source == VideoCoverSource.auto) {
        _cover = VideoCoverChoice.auto(thumbnailUrl: info.thumbnailUrl);
      }
    });
    _changed();
  }

  /// The picture the video card shows in the form.
  String? get _coverPreview {
    final c = _cover;
    if (c == null) return _event?.videoPicture;
    return switch (c.source) {
      VideoCoverSource.auto => c.thumbnailUrl,
      VideoCoverSource.photo => (c.photoIndex ?? 0) < _photos.length
          ? (_photos[c.photoIndex ?? 0].displayPath)
          : null,
      VideoCoverSource.picked => c.localPath,
    };
  }

  /// CR-10.3.3 – Change cover.
  Future<void> _changeCover() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            enabled: _photos.isNotEmpty,
            leading: const Icon(LucideIcons.images),
            title: const Text('Use an event photo'),
            subtitle: Text(_photos.isEmpty ? 'Add photos first' : 'No new file is stored'),
            onTap: () => Navigator.pop(s, 'photo'),
          ),
          ListTile(
            leading: const Icon(LucideIcons.imagePlus),
            title: const Text('Choose a picture'),
            onTap: () => Navigator.pop(s, 'picked'),
          ),
          ListTile(
            leading: const Icon(LucideIcons.sparkles),
            title: const Text('Use automatic picture'),
            onTap: () => Navigator.pop(s, 'auto'),
          ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'photo':
        final i = await showModalBottomSheet<int>(
          context: context,
          showDragHandle: true,
          builder: (s) => SafeArea(
            child: SizedBox(
              height: 120,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (var i = 0; i < _photos.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Semantics(
                        button: true,
                        label: 'Photo ${i + 1}',
                        child: InkWell(
                          onTap: () => Navigator.pop(s, i),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 140,
                              height: 100,
                              child: FramedImage(path: _photos[i].displayPath),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        if (i != null && mounted) setState(() => _cover = VideoCoverChoice.photo(i));
      case 'picked':
        final f = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
        if (f != null && mounted) setState(() => _cover = VideoCoverChoice.picked(f.path));
      case 'auto':
        setState(() => _cover = VideoCoverChoice.auto(thumbnailUrl: _videoInfo?.thumbnailUrl));
        if (_videoInfo == null) {
          _videoCheckedFor = null;
          unawaited(_checkVideo());
        }
    }
    _changed();
  }

  // ── Checks (CR-09.6) ──────────────────────────────────────────────────

  EventFormValues get _formValues => EventFormValues(
        organizerId: _organizerId,
        categoryId: _categoryId,
        title: _title.text,
        venue: _venue.text,
        descriptionDoc: _doc,
        start: _start,
        end: _end,
        video: _video.text,
        registration: _registration.text,
        registrationOpens: _regOpens,
        registrationCloses: _regCloses,
        cardDateMode: _cardMode,
        cardDateText: _cardText.text,
        isLive: _isLive,
        datesChanged: _event == null || _event!.startsAt != _start || _event!.endsAt != _end,
        maxLeadDays: _limits.maxLeadDays,
      );

  Object? _valueOf(EventField f) => switch (f) {
        EventField.organizer => _organizerId,
        EventField.category => _categoryId,
        EventField.title => _title.text,
        EventField.venue => _venue.text,
        EventField.start => _start,
        EventField.end => _end,
        EventField.cardDate => '${_cardMode.db}:${_cardText.text}',
        EventField.registration => _registration.text,
        EventField.registrationOpens => _regOpens,
        EventField.registrationCloses => _regCloses,
        EventField.description => jsonEncode(_doc),
        EventField.photos => _photos.length,
        EventField.video => _video.text,
      };

  /// What is marked now: the form's own checks after the first attempt,
  /// plus server errors until their field is changed (CR-09.6.8 / 09.6.9).
  Map<EventField, String> get _problems {
    final out = <EventField, String>{};
    if (_attempt != null) out.addAll(checkEventForm(_formValues, publish: _attempt!));
    _server.forEach((f, v) {
      if (_valueOf(f) == v.$2) out.putIfAbsent(f, () => v.$1);
    });
    if (_failedPhotos.isNotEmpty) out.putIfAbsent(EventField.photos, () => _photoMessage);
    return {for (final f in EventField.values) if (out[f] != null) f: out[f]!};
  }

  String get _photoMessage => _failedPhotos.length == 1
      ? '1 photo did not upload. Tap Retry.'
      : '${_failedPhotos.length} photos did not upload. Tap Retry.';

  Future<void> _jumpTo(EventField f) async {
    final ctx = _keys[f]!.currentContext;
    if (ctx == null) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      alignment: 0.15,
    );
    _focus[f]?.requestFocus();
  }

  void _report(Map<EventField, String> problems) {
    Haptics.error();
    final n = problems.length;
    final what = n == 1 ? '1 thing to fix' : '$n things to fix';
    showSnack(context, '$what — see the marked fields', error: true);
    final first = problems.entries.first;
    // CR-09.6.11: TalkBack reads the number of problems and the first one.
    SemanticsService.sendAnnouncement(
      View.of(context),
      '$what. ${first.key.label}: ${first.value}',
      Directionality.of(context),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(first.key));
  }

  // ── Saving (CR-09.2) ──────────────────────────────────────────────────

  Future<void> _save({required bool publish}) async {
    if (_busy || !_ready) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _attempt = publish;
      _offline = false;
      _server.clear();
    });
    final problems = checkEventForm(_formValues, publish: publish);
    if (problems.isNotEmpty) {
      _report(problems);
      return;
    }
    if (_checkingVideo) {
      showSnack(context, 'Checking the video link… try again in a moment.');
      return;
    }
    final videoLink = LinkRules.clean(_video.text);
    final draft = EventDraft(
      organizerId: _organizerId!,
      categoryId: _categoryId!,
      title: _title.text,
      venue: _venue.text,
      descriptionDoc: RichDoc.normalize(_doc),
      startsAt: _start!,
      endsAt: _end,
      videoUrl: videoLink,
      registrationUrl: LinkRules.clean(_registration.text),
      photos: _photos,
      registrationOpensAt: _regOpens,
      registrationClosesAt: _regCloses,
      cardDateMode: _cardMode,
      cardDateText: _cardText.text,
      video: videoLink != null && videoLink == _videoInfo?.url ? _videoInfo : null,
      cover: _cover,
    );
    final repo = ref.read(eventRepositoryProvider);
    void step(String s) {
      if (mounted) setState(() => _busyStep = s);
    }

    final wasLive = _isLive;
    setState(() => _busyStep = 'Saving…');
    String? id = _event?.id ?? _draftId;
    try {
      if (_event == null && _draftId != null) {
        // The draft exists; read it before changing it (CR-09.2.3).
        await _adoptSaved(_draftId!);
        if (_event == null) throw const AppException(AppException.offlineMessage, offline: true);
      }
      if (_event == null) {
        id = await repo.createDraft(draft, onProgress: step);
        _draftId = id;
        await _adoptSaved(id);
      } else {
        await repo.updateEvent(_event!, draft, onProgress: step);
      }
      if (publish && (_event == null || _event!.isDraft)) {
        step('Publishing…');
        await repo.publish(id!);
      }
      ref.read(eventsVersionProvider.notifier).bump();
      Haptics.success();
      _leaving = true;
      await _dropCopy();
      if (!mounted) return;
      showSnack(
        context,
        publish
            ? 'Published! Followers will be notified.'
            : (wasLive ? 'Changes saved.' : 'Saved as a draft. Only your organizer\'s admins can see it.'),
        success: true,
      );
      Navigator.of(context).pop(id);
    } on PhotoUploadFailure catch (f) {
      // CR-09.2.4: the event is saved; the form stays open with Retry.
      ref.read(eventsVersionProvider.notifier).bump();
      final failedSlots = [for (final s in _photos) if (s.isNew && f.failedPaths.contains(s.localPath)) s];
      _draftId ??= f.eventId;
      await _adoptSaved(f.eventId, keepPhotos: failedSlots);
      if (!mounted) return;
      setState(() => _failedPhotos = f.failedPaths.toSet());
      Haptics.error();
      showSnack(context, f.message, error: true);
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(EventField.photos));
    } on AppException catch (e) {
      if (!mounted) return;
      if (e.offline) {
        // CR-09.6.10: banner with Retry; everything entered is kept.
        setState(() => _offline = true);
        Haptics.error();
        if (_scroll.hasClients) {
          _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
        return;
      }
      final field = fieldForServerError(e.message);
      if (field == null) {
        Haptics.error();
        showSnack(context, e.message, error: true);
        return;
      }
      setState(() => _server[field] = (e.message, _valueOf(field)));
      _report({field: e.message});
    } finally {
      if (mounted) setState(() => _busyStep = null);
    }
  }

  /// After a save, the form edits the saved event: after the first save of
  /// a new event that is the draft (CR-09.2.3). The saved state becomes the
  /// new "unchanged" state; [keepPhotos] (photos that did not upload) stay in
  /// the form after the saved ones.
  Future<void> _adoptSaved(String id, {List<PhotoSlot> keepPhotos = const []}) async {
    final wasNew = _event == null;
    EventItem? fresh;
    try {
      fresh = await ref.read(eventRepositoryProvider).getEvent(id);
    } on AppException {
      fresh = null;
    }
    if (!mounted) return;
    if (fresh != null) {
      final saved = fresh;
      setState(() {
        _event = saved;
        _draftId = null;
        _photos = [for (final p in saved.photos) PhotoSlot.existing(p)];
        _cover = null;
        _baseline = _snapshot();
        _photos = [..._photos, ...keepPhotos];
      });
    }
    if (wasNew) await ref.read(localCacheProvider).remove('eventForm.new');
    await _saveCopy();
  }

  // ── Building ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(currentProfileProvider);
    final refData = ref.watch(referenceDataProvider).value;
    ref.watch(appLimitsProvider);
    final isSuper = profile?.isSuperAdmin ?? false;
    final title = _editing || widget.existing != null ? 'Edit event' : (isSuper ? 'Post Event' : 'Create Event');

    return PopScope(
      canPop: _leaving || (!_busy && !_dirty),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && _dirty) _confirmLeave();
      },
      child: GradientScaffold(
        title: title,
        actions: [
          if (_ready)
            TextButton.icon(
              onPressed: _busy ? null : _preview,
              icon: const Icon(LucideIcons.eye, size: 20),
              label: const Text('Preview'),
            ),
        ],
        body: _loading
            ? Center(child: PulseLoader(label: widget.duplicateOf != null ? 'Copying the event…' : 'Loading the event…'))
            : _loadError != null
                ? EmptyState(
                    icon: LucideIcons.cloudOff,
                    title: "Couldn't load the event",
                    message: _loadError!.message,
                    action: SizedBox(
                      width: 160,
                      child: ElevatedButton.icon(
                        onPressed: _load,
                        icon: const Icon(LucideIcons.refreshCw),
                        label: const Text('Retry'),
                      ),
                    ),
                  )
                : Stack(
                    children: [
                      _form(context, profile, refData, isSuper),
                      if (_busy) _BusyOverlay(step: _busyStep!),
                    ],
                  ),
        bottomNavigationBar: _bottomBar(context),
      ),
    );
  }

  Widget _busyDayHint(BuildContext context) {
    final start = _start;
    if (start == null) return const SizedBox.shrink();
    final w = DhakaTime.wall(start);
    final day = DateTime(w.year, w.month, w.day);
    final others = [
      for (final e in ref.watch(busyDayProvider(day)).value ?? const <EventItem>[])
        if (e.id != _event?.id && e.id != _draftId) e,
    ];
    if (others.isEmpty) return const SizedBox.shrink();
    final n = others.length;
    final names = others.take(3).map((e) => '${e.title} (${Fmt.time(e.startsAt)})').join(', ');
    final text = '${n == 1 ? '1 other event' : '$n other events'} that day: $names${n > 3 ? ', …' : ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (s) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(s).height * 0.7),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text('Other events on ${Fmt.date(start)}', style: Theme.of(s).textTheme.titleMedium),
                  ),
                  for (final e in others)
                    EventTile(
                      event: e,
                      onTap: () => Navigator.of(s).push(MaterialPageRoute(
                        builder: (_) => EventDetailsScreen(eventId: e.id, initial: e),
                      )),
                    ),
                ],
              ),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(LucideIcons.notepadText, size: 16, color: context.palette.mutedText),
            const SizedBox(width: 6),
            Expanded(
              child: Text(text, style: TextStyle(fontSize: 12.5, color: context.palette.mutedText)),
            ),
          ]),
        ),
      ),
    );
  }

  /// CR-09.3.4 / CR-09.3.5 – "Opens: …" with Test; the http note.
  Widget _linkPreview(String text, {required VoidCallback onTest}) {
    final check = LinkRules.check(text, maxChars: 500);
    if (!check.ok) return const SizedBox.shrink();
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Opens: ${check.url}',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.mutedText)),
              if (check.insecure)
                const Text(LinkRules.insecureNote, style: TextStyle(fontSize: 12.5, color: AppColors.warning)),
            ]),
          ),
          TextButton.icon(
            onPressed: onTest,
            icon: const Icon(LucideIcons.externalLink, size: 18),
            label: const Text('Test'),
          ),
        ],
      ),
    );
  }

  Widget _note(String text, {bool warning = false}) {
    final p = context.palette;
    final color = warning ? AppColors.warning : p.mutedText;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: warning ? AppColors.warning.withValues(alpha: p.isDark ? 0.2 : 0.12) : p.chipBackground,
        borderRadius: BorderRadius.circular(12),
        border: warning ? Border.all(color: AppColors.warning) : null,
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(warning ? LucideIcons.triangleAlert : LucideIcons.info, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: p.text))),
      ]),
    );
  }

  Widget _videoSection(BuildContext context) {
    final check = LinkRules.check(_video.text);
    if (!check.ok) return const SizedBox.shrink();
    final info = _videoInfo != null && _videoInfo!.url == check.url ? _videoInfo : null;
    final showSaved = info == null && _event?.videoUrl == check.url;
    if (_checkingVideo) {
      return const Padding(
        padding: EdgeInsets.only(top: 10),
        child: Row(children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Text('Checking the link…'),
        ]),
      );
    }
    if (info == null && !showSaved) return const SizedBox.shrink();
    final platform = info?.platform ?? _event?.videoPlatform;
    final kind = info?.kind ?? _event?.videoKind;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (info != null && !info.checked)
          _note("Couldn't preview this link. Students will see a standard video card.")
        else
          _note('Check that this is the right video.'),
        if (info?.postLink ?? false)
          _note(
            'This link opens a ${info!.platform} post, not the video alone. To link the video directly: '
            'open the video in ${info.platform} → Share → Copy link.',
            warning: true,
          ),
        if (info?.maybePrivate ?? false)
          _note(
            'This video may not be public. Students who aren\'t signed in to ${info!.platform} '
            'may not be able to watch it.',
            warning: true,
          ),
        const SizedBox(height: 10),
        VideoCard(
          url: check.url!,
          eventTitle: _title.text.trim().isEmpty ? 'Your event' : _title.text.trim(),
          platform: platform,
          kind: kind,
          title: info?.title ?? (showSaved ? _event?.videoTitle : null),
          durationS: info?.durationS ?? (showSaved ? _event?.videoDurationS : null),
          picture: _coverPreview,
          playable: info?.playable ?? (showSaved ? _event?.videoPlayable : null),
        ),
        Wrap(spacing: 8, children: [
          TextButton.icon(
            onPressed: () => VideoPlayback.play(context, ref,
                url: check.url!, platform: platform, playable: info?.playable ?? _event?.videoPlayable),
            icon: const Icon(LucideIcons.circlePlay),
            label: const Text('Test'),
          ),
          TextButton.icon(
            onPressed: _changeCover,
            icon: const Icon(LucideIcons.image),
            label: const Text('Change cover'),
          ),
        ]),
      ],
    );
  }

  Widget _form(BuildContext context, Profile? profile, ReferenceData? refData, bool isSuper) {
    final p = context.palette;
    final problems = _problems;
    final organizer = refData?.organizer(_organizerId);
    final limits = _limits;
    final now = DateTime.now();
    String? err(EventField f) => problems[f];
    Widget keyed(EventField f, Widget child) => KeyedSubtree(key: _keys[f], child: child);
    final latestStart = now.add(Duration(days: limits.maxLeadDays));
    final regLast = _start ?? latestStart;

    return ListView(
      controller: _scroll,
      // Every field is built, so "jump to the field" always finds it
      // (CR-09.6.5), also far below the screen.
      cacheExtent: 100000,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
      children: [
        KeyedSubtree(key: _topKey, child: const SizedBox.shrink()),
        if (_offline)
          _ConnectionBanner(onRetry: () => _save(publish: _attempt ?? false)),
        if (problems.isNotEmpty) _ProblemBox(problems: problems, onTap: _jumpTo),
        if (_event != null && _event!.status != EventStatus.published)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('Status: ${_event!.status.label}',
                style: TextStyle(color: p.mutedText, fontWeight: FontWeight.w600)),
          ),
        _group('Basics', [
          // Organizer: fixed for admins, any organizer for Super Admins (R4 table).
          keyed(
            EventField.organizer,
            isSuper && !_editing
                ? SearchPickerField<String>(
                    label: 'Organizer',
                    hint: 'Choose the club or institute',
                    allowClear: false,
                    value: _organizerId,
                    errorText: err(EventField.organizer),
                    noun: 'organizer',
                    options: refData == null ? const [] : organizerOptions(refData),
                    onChanged: (v) {
                      _organizerId = v;
                      _changed();
                    },
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const FieldLabel('Organizer'),
                      InputDecorator(
                        decoration: const InputDecoration(enabled: false),
                        child: Row(children: [
                          if (organizer != null) OrganizerIcon(type: organizer.type, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(organizer?.name ?? _event?.organizerName ?? profile?.organizerName ?? '—'),
                          ),
                          const Icon(LucideIcons.lock, size: 16),
                        ]),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          keyed(
            EventField.category,
            SearchPickerField<String>(
              label: 'Category',
              hint: 'Choose a category',
              allowClear: false,
              value: _categoryId,
              errorText: err(EventField.category),
              noun: 'category',
              options: refData == null ? const [] : categoryOptions(refData),
              onChanged: (v) {
                _categoryId = v;
                _changed();
              },
            ),
          ),
          const SizedBox(height: 14),
          keyed(
            EventField.title,
            AppTextField(
              controller: _title,
              focusNode: _focus[EventField.title],
              label: 'Title',
              hint: 'e.g. CPC Intra-University Hackathon 2026',
              maxLength: AppRules.titleMax,
              showCounter: true,
              textCapitalization: TextCapitalization.sentences,
              errorText: err(EventField.title),
            ),
          ),
          const SizedBox(height: 8),
          keyed(
            EventField.venue,
            AppTextField(
              controller: _venue,
              focusNode: _focus[EventField.venue],
              label: 'Venue',
              hint: 'e.g. Knowledge Tower, Room 1001',
              maxLength: AppRules.venueMax,
              textCapitalization: TextCapitalization.words,
              errorText: err(EventField.venue),
            ),
          ),
        ]),
        // ── Dates: Start → End, then Registration, then the card date (D-1.1-16) ──
        _group('When', [
          keyed(
            EventField.start,
            DateTimeField(
              label: 'Start date & time',
              value: _start,
              first: now,
              last: latestStart,
              showDistance: true,
                onChanged: (v) {
                _start = v;
                _changed();
              },
              info: 'From 1 hour from now up to ${limits.maxLeadDays} days ahead (Dhaka time).',
              errorText: err(EventField.start),
              footer: _busyDayHint(context),
            ),
          ),
          const SizedBox(height: 14),
          keyed(
            EventField.end,
            DateTimeField(
              label: 'End date & time (optional)',
              value: _end,
              first: _start ?? now,
              last: (_start ?? now).add(AppRules.maxDuration),
              propose: _start?.add(const Duration(hours: 2)),
              optional: true,
              onChanged: (v) {
                _end = v;
                _changed();
              },
              info: 'At most 7 days after the start. The event is deleted automatically '
                  '24 hours after it ends (or after the start when no end is given).',
              errorText: err(EventField.end),
            ),
          ),
        ]),
        _group('Registration', [
          keyed(
            EventField.registration,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AppTextField(
                controller: _registration,
                focusNode: _focus[EventField.registration],
                label: 'Registration link (optional)',
                hint: 'forms.gle/… or https://…',
                keyboardType: TextInputType.url,
                errorText: err(EventField.registration),
                info: 'Shown as a "Register" button. Any common form works: forms.gle/abc, www.example.com or a '
                    'full https:// link. Leave it empty for events without registration.',
              ),
              _linkPreview(_registration.text,
                  onTest: () => LinkOpener.open(context, LinkRules.clean(_registration.text)!)),
            ]),
          ),
          const SizedBox(height: 14),
          keyed(
            EventField.registrationOpens,
            DateTimeField(
              label: 'Registration opens (optional)',
              value: _regOpens,
              first: now.subtract(const Duration(days: 60)),
              last: _regCloses ?? regLast,
              optional: true,
              onChanged: (v) {
                _regOpens = v;
                _changed();
              },
              info: 'Before this time the card shows "Registration opens …" and Register is disabled. '
                  'Followers get "Registration open" when it opens.',
              errorText: err(EventField.registrationOpens),
            ),
          ),
          const SizedBox(height: 14),
          keyed(
            EventField.registrationCloses,
            DateTimeField(
              label: 'Registration closes (optional)',
              value: _regCloses,
              first: _regOpens ?? now,
              last: regLast,
              defaultTime: const TimeOfDay(hour: 23, minute: 59),
              optional: true,
              onChanged: (v) {
                _regCloses = v;
                if (v == null && _cardMode == CardDateMode.registrationDeadline) _cardMode = CardDateMode.event;
                _changed();
              },
              info: 'No later than the event start. People who marked the event Interested get '
                  '"Registration closes tomorrow" 24 hours before.',
              errorText: err(EventField.registrationCloses),
            ),
          ),
        ]),
        // D-1.1-16 – the card date comes after Registration closes, so
        // "Registration deadline" can be chosen once that date is set.
        _group('Event card', [
          keyed(EventField.cardDate, _cardDateField(context, err(EventField.cardDate))),
        ]),
        _group('Description', [
          keyed(
            EventField.description,
            DescriptionField(
              doc: _doc,
              focusNode: _focus[EventField.description],
              errorText: err(EventField.description),
              onChanged: (d) {
                _doc = d;
                _changed();
              },
            ),
          ),
        ]),
        _group('Photos', [
          keyed(
            EventField.photos,
            PhotoPickerField(
              photos: _photos,
              failed: _failedPhotos,
              maxPhotos: limits.maxPhotos,
              maxMb: limits.maxPhotoMb,
              errorText: _failedPhotos.isEmpty ? err(EventField.photos) : null,
              onRetry: () => _save(publish: _attempt ?? false),
              onChanged: (v) {
                // A video cover that was a removed photo goes back to automatic.
                final c = _cover;
                if (c != null && c.source == VideoCoverSource.photo) {
                  final old = (c.photoIndex ?? 0) < _photos.length ? _photos[c.photoIndex ?? 0] : null;
                  final i = old == null ? -1 : v.indexOf(old);
                  _cover = i < 0 ? VideoCoverChoice.auto(thumbnailUrl: _videoInfo?.thumbnailUrl) : VideoCoverChoice.photo(i);
                }
                _photos = v;
                _failedPhotos = _failedPhotos.where((path) => v.any((s) => s.localPath == path)).toSet();
                _changed();
              },
            ),
          ),
        ]),
        _group('Video', [
          keyed(
            EventField.video,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AppTextField(
                controller: _video,
                focusNode: _focus[EventField.video],
                label: 'Video link (optional)',
                hint: 'youtu.be/…, facebook.com/…, any video link',
                keyboardType: TextInputType.url,
                errorText: err(EventField.video),
                onChanged: (v) {
                  // A pasted link is checked at once (CR-10.2.1).
                  if ((v.length - (_videoCheckedFor ?? '').length).abs() > 8) unawaited(_checkVideo());
                },
                info: 'Only a link is saved; videos are never uploaded. Any video link works: YouTube, Facebook, '
                    'Instagram, TikTok, Vimeo, Google Drive, a .mp4 file or another website.\n\n'
                    'Google Drive: open the video in Drive → Share → General access → '
                    '"Anyone with the link", then copy the link.',
              ),
              _videoSection(context),
            ]),
          ),
        ]),
      ],
    );
  }

  /// Guide v2, section 11 – the form's cards: a frosted card with an
  /// overline. The fields keep the CR-01.4.6 order.
  Widget _group(String overline, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: FrostedCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Overline(overline, padding: const EdgeInsets.only(bottom: 12)),
              ...children,
            ],
          ),
        ),
      );

  /// CR-01.5 – Date shown on the card.
  Widget _cardDateField(BuildContext context, String? error) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(
          'Date shown on the card',
          error: error != null,
          info: 'Event details always show the full schedule. Sorting, the Calendar and reminders always use the '
              'real start date.',
        ),
        Semantics(
          container: true,
          label: 'Date shown on the card',
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final m in CardDateMode.values)
                ChoiceChip(
                  label: Text(m.label),
                  selected: _cardMode == m,
                  onSelected: m == CardDateMode.registrationDeadline && _regCloses == null
                      ? null
                      : (_) {
                          Haptics.tap();
                          setState(() => _cardMode = m);
                          _changed();
                        },
                ),
            ],
          ),
        ),
        if (_regCloses == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Set "Registration closes" above to use "Registration deadline".',
                style: TextStyle(fontSize: 12, color: p.mutedText)),
          ),
        if (_cardMode == CardDateMode.custom) ...[
          const SizedBox(height: 8),
          AppTextField(
            controller: _cardText,
            focusNode: _focus[EventField.cardDate],
            label: 'Text on the card',
            hint: 'e.g. Round 1: 20 Nov · Final: 5 Dec',
            maxLength: AppRules.cardDateMax,
            showCounter: true,
            errorText: error,
          ),
        ] else if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
          ),
      ],
    );
  }

  Widget _bottomBar(BuildContext context) {
    final enabled = _ready;
    return StickyBottomBar(
      child: _isLive
              ? BusyButton(
                  label: 'Save changes',
                  icon: LucideIcons.check,
                  busy: _busy,
                  onPressed: enabled ? () => _save(publish: false) : null,
                )
              : Row(children: [
                  Expanded(
                    child: BusyButton(
                      label: 'Save draft',
                      icon: LucideIcons.save,
                      outlined: true,
                      busy: _busy,
                      onPressed: enabled ? () => _save(publish: false) : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: BusyButton(
                      label: 'Publish',
                      icon: LucideIcons.send,
                      busy: _busy,
                      onPressed: enabled ? () => _save(publish: true) : null,
                    ),
                  ),
                ]),
    );
  }
}

/// CR-09.6.6 – the red box at the top: "2 things to fix: Start date ·
/// Description"; each item jumps to its field.
class _ProblemBox extends StatelessWidget {
  const _ProblemBox({required this.problems, required this.onTap});

  final Map<EventField, String> problems;
  final ValueChanged<EventField> onTap;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final n = problems.length;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
        decoration: BoxDecoration(
          color: error.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: error, width: 1.4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(LucideIcons.circleAlert, color: error, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  problemsSummary(problems.keys),
                  style: TextStyle(color: error, fontWeight: FontWeight.w700),
                  semanticsLabel: '${n == 1 ? '1 thing' : '$n things'} to fix',
                ),
              ),
            ]),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              children: [
                for (final f in problems.keys)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: error,
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => onTap(f),
                    child: Text(f.label, style: const TextStyle(decoration: TextDecoration.underline)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// CR-09.6.10 – connection problem: everything entered is kept.
class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: p.isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.warning),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.wifiOff, color: AppColors.warning),
          const SizedBox(width: 10),
          const Expanded(
            child: Text("You're offline, so nothing was saved yet. Everything you entered is kept."),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _BusyOverlay extends StatelessWidget {
  const _BusyOverlay({required this.step});

  final String step;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.35),
          child: Center(
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const PulseMark(size: 40, semanticLabel: null),
                  const SizedBox(height: 14),
                  Text(step),
                ]),
              ),
            ),
          ),
        ),
      );
}
