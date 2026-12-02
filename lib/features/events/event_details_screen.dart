import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/services/link_opener.dart';
import '../../core/services/photo_saver.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/links.dart';
import '../../core/services/calendar_service.dart';
import '../../core/widgets/action_option.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/pulse_loader.dart';
import '../../data/models/event.dart';
import '../../state/events_state.dart';
import '../../state/live_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../organizers/organizer_page_screen.dart';
import '../feedback/feedback_widgets.dart';
import 'event_actions.dart';
import 'event_messages.dart';
import 'event_preview_screen.dart';
import 'photo_viewer.dart';
import 'video/video_card.dart';
import 'widgets/event_schedule.dart';
import 'widgets/event_widgets.dart';
import 'widgets/interest_button.dart';

/// R4.9 – Event details: photo carousel with zoom, video, formatted
/// description, date/venue/organizer/category, countdown, and buttons for
/// Interested (CR-13), Share, Register and Report.
class EventDetailsScreen extends ConsumerStatefulWidget {
  const EventDetailsScreen({super.key, required this.eventId, this.initial, this.preview = false});

  final String eventId;
  final EventItem? initial;

  /// CR-04.3 – shows [initial] only (form values), with nothing saved.
  final bool preview;

  @override
  ConsumerState<EventDetailsScreen> createState() => _EventDetailsScreenState();
}

class _EventDetailsScreenState extends ConsumerState<EventDetailsScreen> {
  bool _busy = false;
  int _celebrate = 0;

  Future<void> _toggleInterest(EventItem e) async {
    if (widget.preview) {
      showSnack(context, 'Preview — nothing is saved.');
      return;
    }
    setState(() => _busy = true);
    final on = await toggleInterest(context, ref, e);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (on == true) _celebrate++;
    });
  }

  /// R4.7 – title, organizer, date, venue and registration link.
  Future<void> _share(EventItem e) async {
    Haptics.tap();
    final text = StringBuffer()
      ..writeln(e.title)
      ..writeln('By ${e.organizerName}')
      ..writeln('🗓 ${Fmt.range(e.startsAt, e.endsAt)}')
      ..writeln('📍 ${e.venue}');
    if (e.registrationUrl != null && e.showsRegister) text.writeln('Register: ${e.registrationUrl}');
    text.write('\nShared from DIU Pulse');
    await SharePlus.instance.share(ShareParams(text: text.toString(), subject: e.title));
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<EventItem?> async =
        widget.preview ? AsyncData(widget.initial) : ref.watch(eventDetailsProvider(widget.eventId));
    final profile = ref.watch(currentProfileProvider);
    final loaded = async.value;
    // Prefer the freshest data; fall back to the card that was tapped.
    final e = loaded ?? widget.initial;
    if (async.hasValue && loaded == null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: LucideIcons.calendarX,
          title: 'This event is no longer available',
          message: 'It may have ended, been deleted or moved to drafts.',
          action: SizedBox(
            width: 180,
            child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Back to the feed')),
          ),
        ),
      );
    }
    if (e == null) {
      return Scaffold(
        appBar: AppBar(),
        body: async.hasError
            ? ErrorRetry(message: '${async.error}', onRetry: () => ref.invalidate(eventDetailsProvider(widget.eventId)))
            : const Center(child: PulseLoader()),
      );
    }
    final event = e;
    final p = context.palette;
    final canManage = !widget.preview &&
        profile != null &&
        (profile.isSuperAdmin || (profile.isAdmin && profile.organizerId == event.organizerId));
    final photos = event.photos.isNotEmpty
        ? event.photos
        : [
            if (event.thumbPath != null)
              EventPhoto(id: 'x', eventId: event.id, fullPath: event.thumbPath!, thumbPath: event.thumbPath!),
          ];
    // CR-08.5.2 – the gallery's height follows the cover's shape, between
    // 4:5 (tall posters) and 16:9 (wide photos).
    final size = MediaQuery.sizeOf(context);
    final cover = photos.isEmpty ? null : photos.first;
    final ratio = cover?.width != null && cover?.height != null && cover!.height! > 0
        ? (cover.width! / cover.height!).clamp(0.8, 16 / 9)
        : 16 / 9;
    final galleryHeight = (size.width / ratio).clamp(200.0, size.height * 0.62);
    final regNote = EventSchedule.registerNote(event);
    final regState = event.registrationState();

    final showCountdown = !event.isCancelled && !event.hasEnded;
    // Guide v2, section 10 – Event detail: the photo header with round
    // buttons, a sheet overlapping it by 28 px, tags, title, organizer card,
    // countdown strip, info card, About, feedback and messages, and the
    // sticky Interested bar.
    return Scaffold(
      backgroundColor: p.gradient[1],
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: galleryHeight,
            backgroundColor: p.gradient.first,
            surfaceTintColor: Colors.transparent,
            automaticallyImplyLeading: false,
            leadingWidth: 64,
            leading: Center(
              child: RoundIconButton(
                icon: LucideIcons.arrowLeft,
                tooltip: 'Back',
                onPhoto: true,
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
            actions: [
              if (!widget.preview) ...[
                RoundIconButton(icon: LucideIcons.share2, tooltip: 'Share', onPhoto: true, onPressed: () => _share(event)),
                const SizedBox(width: 8),
                if (canManage)
                  RoundIconButton(
                    icon: LucideIcons.ellipsisVertical,
                    tooltip: 'Manage event',
                    onPhoto: true,
                    onPressed: () => showEventActions(context, ref, event),
                  )
                else if (!event.isDraft)
                  RoundIconButton(
                    icon: LucideIcons.ellipsisVertical,
                    tooltip: 'More',
                    onPhoto: true,
                    onPressed: () => showActionSheet<void>(
                      context,
                      title: event.title,
                      options: (sheet) => [
                        ActionOption(
                          icon: LucideIcons.flag,
                          title: 'Report',
                          subtitle: 'Wrong, harmful or misleading event',
                          destructive: true,
                          onTap: () {
                            Navigator.pop(sheet);
                            showReportDialog(context, ref, event);
                          },
                        ),
                      ],
                    ),
                  ),
                const SizedBox(width: 12),
              ],
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: _Carousel(event: event, photos: photos),
            ),
            // The content sheet's rounded top, drawn as the bar's bottom so
            // it sits over the photo (a translated sheet would slide under
            // the pinned bar).
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(28),
              child: Container(
                height: 28,
                decoration: BoxDecoration(
                  color: p.gradient[1],
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: KeyedSubtree(
              child: Container(
                decoration: BoxDecoration(color: p.gradient[1]),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.preview) ...[
                      const PreviewBanner(),
                      const SizedBox(height: 12),
                    ],
                    Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      CategoryChip(name: event.categoryName),
                      if (event.status == EventStatus.published && !event.hasEnded)
                        event.isOngoing
                            ? StatusTag('Happening now', tone: p.success, dot: true)
                            : StatusTag('Upcoming', tone: p.success, dot: true),
                      if (event.status == EventStatus.published && event.hasEnded) StatusTag('Ended', tone: p.info),
                    ]),
                    const SizedBox(height: 10),
                    Text(event.title,
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                          letterSpacing: -0.3,
                          decoration: event.isCancelled ? TextDecoration.lineThrough : null,
                        )),
                    if (event.status != EventStatus.published) ...[
                      const SizedBox(height: 12),
                      StatusBanner(event: event),
                    ],
                    const SizedBox(height: 14),
                    // CR-03.5.1 – the organizer card opens its page.
                    FrostedCard(
                      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                      onTap: widget.preview ? null : () => openOrganizerPage(context, event.organizerId),
                      child: Row(children: [
                        InitialsAvatar(name: event.organizerName, size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(event.organizerName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                            Text('Organized by · ${event.organizerType.label}',
                                style: TextStyle(color: p.mutedText, fontSize: 12.5, fontWeight: FontWeight.w500)),
                          ]),
                        ),
                        Icon(LucideIcons.chevronRight, size: 18, color: p.mutedText),
                      ]),
                    ),
                    // The one countdown on the page (D-1.1-15): the date, and the
                    // days / hours / minutes boxes until it starts.
                    if (showCountdown) ...[
                      const SizedBox(height: 12),
                      HeroCard(
                        padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(event.isOngoing ? 'HAPPENING NOW' : 'STARTS IN',
                                  style: const TextStyle(
                                      fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.leafLight)),
                              const SizedBox(height: 4),
                              Text(Fmt.friendlyDate(event.startsAt),
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                            ]),
                          ),
                          if (!event.isOngoing) FittedBox(child: CountdownBoxes(until: event.startsAt)),
                        ]),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FrostedCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(children: [
                        // CR-01.5.3 – the complete schedule, whatever the card shows.
                        _InfoRow(icon: LucideIcons.calendar, label: 'Event', value: Fmt.range(event.startsAt, event.endsAt)),
                        if (!widget.preview && !event.hasEnded && !event.isCancelled)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () async {
                                Haptics.tap();
                                final ok = await CalendarService.add(event);
                                if (!ok && context.mounted) {
                                  showSnack(context, 'No calendar app on this phone could open the entry.', error: true);
                                }
                              },
                              icon: const Icon(LucideIcons.calendarPlus, size: 16),
                              label: const Text('Add to calendar'),
                            ),
                          ),
                        if (event.registrationOpensAt != null || event.registrationClosesAt != null) ...[
                          Divider(height: 18, color: p.divider),
                          _InfoRow(
                            icon: LucideIcons.clipboardList,
                            label: 'Registration',
                            value: [
                              if (event.registrationOpensAt != null)
                                'Opens ${EventSchedule.moment(event.registrationOpensAt!)}',
                              if (event.registrationClosesAt != null)
                                'Closes ${EventSchedule.moment(event.registrationClosesAt!)}',
                              ?EventSchedule.cardRegistration(event),
                            ].join('\n'),
                          ),
                        ],
                        if (event.cardDateMode == CardDateMode.custom && (event.cardDateText ?? '').isNotEmpty) ...[
                          Divider(height: 18, color: p.divider),
                          _InfoRow(icon: LucideIcons.notebookText, label: 'Schedule note', value: event.cardDateText!),
                        ],
                        Divider(height: 18, color: p.divider),
                        _InfoRow(icon: LucideIcons.mapPin, label: 'Where', value: event.venue),
                        // D-1.1-15 – the countdown lives only in the strip above.
                      ]),
                    ),
                    // CR-01.2.4 / CR-01.6 / CR-09.4.4 – Register follows the
                    // registration period and opens the cleaned link.
                    if (event.showsRegister) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: regState == RegistrationState.opensSoon
                            ? null
                            : () => LinkOpener.open(context, LinkRules.clean(event.registrationUrl) ?? event.registrationUrl!),
                        icon: const Icon(LucideIcons.externalLink, size: 18),
                        label: const Text('Register'),
                      ),
                      if (regNote != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(regNote,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.mutedText, fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ),
                    ],
                    if (event.videoUrl != null) ...[
                      const SizedBox(height: 16),
                      VideoCard(
                        url: event.videoUrl!,
                        eventTitle: event.title,
                        platform: event.videoPlatform,
                        kind: event.videoKind,
                        title: event.videoTitle,
                        durationS: event.videoDurationS,
                        picture: event.videoPicture,
                        playable: event.videoPlatform == null ? null : event.videoPlayable,
                      ),
                    ],
                    const SectionHeading('About this event', padding: EdgeInsets.fromLTRB(0, 22, 0, 8)),
                    DefaultTextStyle.merge(
                      style: TextStyle(fontSize: 15, height: 1.6, color: p.bodyText, fontWeight: FontWeight.w500),
                      child: EventDescription(event: event),
                    ),
                    // CR-13.3 – Interested is not registration.
                    if (event.canChangeInterest)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Text(
                          "Interested doesn't register you. Use the registration link or the organizer's instructions.",
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.mutedText, fontSize: 12),
                        ),
                      ),
                    // CR-03.6 – rating after the end; the summary for its admins.
                    if (!widget.preview) EventFeedbackSection(event: event, canManage: canManage),
                    // CR-04.4.4 – messages sent to interested people.
                    if (canManage) EventMessagesSection(event: event),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: !event.canChangeInterest
          ? null
          : _ActionBar(
              event: event,
              interested: watchInterested(ref, event),
              busy: _busy,
              celebrate: _celebrate,
              onToggle: () => _toggleInterest(event),
            ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(icon: icon, tone: context.palette.success, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.35)),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(color: context.palette.mutedText, fontSize: 12.5, fontWeight: FontWeight.w500)),
            ]),
          ),
        ],
      );
}

/// CR-08.3.1 / CR-08.5 – swipeable gallery with dots and "3 / 5"; every
/// photo is shown whole (blurred fill), tapping opens the full-screen
/// viewer, a long press offers Download photo.
class _Carousel extends ConsumerStatefulWidget {
  const _Carousel({required this.event, required this.photos});

  final EventItem event;
  final List<EventPhoto> photos;

  @override
  ConsumerState<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends ConsumerState<_Carousel> {
  int _page = 0;

  Future<Uint8List> _load(String path) async {
    if (path.startsWith('asset:')) return (await rootBundle.load(path.substring(6))).buffer.asUint8List();
    if (path.startsWith('/')) return File(path).readAsBytes();
    return PhotoSaver.download(ref.read(eventRepositoryProvider).photoUrl(path));
  }

  Future<void> _menu(int i) async {
    Haptics.tap();
    final online = ref.read(onlineProvider).value ?? true;
    final go = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: ListTile(
          enabled: online,
          leading: const Icon(LucideIcons.download),
          title: const Text('Download photo'),
          subtitle: online ? null : const Text('Connect to the internet to download'),
          onTap: () => Navigator.pop(s, true),
        ),
      ),
    );
    if (go != true || !mounted) return;
    final path = widget.photos[i].fullPath;
    await PhotoSaver.save(context,
        load: () => _load(path), eventTitle: widget.event.title, number: i + 1, online: online);
  }

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    if (photos.isEmpty) {
      return Hero(
        tag: 'event-image-${widget.event.id}',
        child: FramedImage(path: widget.event.videoPicture, categoryName: widget.event.categoryName),
      );
    }
    final n = photos.length;
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          itemCount: n,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (context, i) {
            final img = FramedImage(
              // Only the photo on screen is loaded in full (CR-08.3.4).
              path: photos[i].fullPath,
              categoryName: widget.event.categoryName,
              semanticLabel: 'Photo ${i + 1} of $n',
            );
            return GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                fullscreenDialog: true,
                builder: (_) => PhotoViewer(
                  paths: [for (final p in photos) p.fullPath],
                  initial: i,
                  eventTitle: widget.event.title,
                ),
              )),
              onLongPress: () => _menu(i),
              child: i == 0 ? Hero(tag: 'event-image-${widget.event.id}', child: img) : img,
            );
          },
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x66000000), Colors.transparent, Colors.transparent, Color(0x55000000)],
                stops: [0, 0.3, 0.7, 1],
              ),
            ),
          ),
        ),
        if (n > 1) ...[
          Positioned(
            right: 12,
            bottom: 38,
            child: IgnorePointer(child: ImageBadge(icon: LucideIcons.images, text: '${_page + 1} / $n')),
          ),
          Positioned(
            bottom: 42,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < n; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 18 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: i == _page ? 1 : 0.6),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Bottom bar: one Interested button (CR-13.1). Nobody sees who or how many
/// people are interested — not even the organizer (1.1 decision).
class _ActionBar extends StatelessWidget {
  const _ActionBar({
    required this.event,
    required this.interested,
    required this.busy,
    required this.celebrate,
    required this.onToggle,
  });

  final EventItem event;
  final bool interested;
  final bool busy;
  final int celebrate;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return StickyBottomBar(
      note: Text(
        interested
            ? "We'll remind you before it starts and tell you if it changes."
            : 'Get reminders and change alerts. Nobody sees who is interested.',
        style: TextStyle(fontSize: 11.5, color: p.mutedText),
      ),
      child: _Celebration(
        trigger: celebrate,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52, minWidth: double.infinity),
          child: interested
              ? OutlinedButton.icon(
                  onPressed: busy ? null : onToggle,
                  icon: busy
                      ? const ButtonSpinnerSmall(color: interestedStar)
                      : const Icon(Icons.star_rounded, color: interestedStar),
                  label: const Text('Interested · tap to remove'),
                )
              : ElevatedButton.icon(
                  onPressed: busy ? null : onToggle,
                  icon: busy ? const ButtonSpinnerSmall() : const Icon(LucideIcons.star),
                  label: const Text('Interested'),
                ),
        ),
      ),
    );
  }
}

/// Small burst of dots when marking Interested (B8 "small celebration animation").
class _Celebration extends StatefulWidget {
  const _Celebration({required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<_Celebration> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didUpdateWidget(covariant _Celebration old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        clipBehavior: Clip.none,
        children: [
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _c,
                builder: (_, _) => _c.isAnimating
                    ? CustomPaint(painter: _BurstPainter(_c.value))
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      );
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.t);

  final double t;
  static const _colors = [AppColors.primaryBright, AppColors.secondary, AppColors.warning, AppColors.error];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    for (var i = 0; i < 18; i++) {
      final angle = i / 18 * 6.283;
      final r = 10 + t * (size.width * 0.45);
      final pos = center + Offset(r * (i.isEven ? 1 : 0.8) * math.cos(angle), r * 0.5 * math.sin(angle));
      canvas.drawCircle(
        pos,
        4 * (1 - t) + 1,
        Paint()..color = _colors[i % _colors.length].withValues(alpha: 1 - t),
      );
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}
